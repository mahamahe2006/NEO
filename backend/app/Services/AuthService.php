<?php

declare(strict_types=1);

namespace NeoAi\Services;

use NeoAi\Config\Database;
use NeoAi\Config\Env;
use NeoAi\Core\HttpException;
use PDO;
use PDOException;
use Throwable;

/**
 * Handles user registration, password verification, multi-device persistent
 * sessions (short-lived HS256 access tokens + rotating SHA-256 hashed refresh
 * tokens in MySQL), token revocation, and password reset requests.
 */
final class AuthService
{
    private const ACCESS_TOKEN_TTL_SECONDS = 900; // 15 minutes
    private const REFRESH_TOKEN_TTL_SECONDS = 2592000; // 30 days
    private static bool $sessionsTableEnsured = false;

    /**
     * Registers a new user in MySQL and creates an initial device session.
     *
     * @return array{
     *   user: array{id: int, fullName: string, email: string},
     *   token: string,
     *   accessToken: string,
     *   refreshToken: string,
     *   expiresIn: int,
     *   refreshExpiresIn: int,
     *   sessionId: string
     * }
     * @throws HttpException
     */
    public function register(
        string $rawName,
        string $rawEmail,
        string $rawPassword,
        string $deviceId = '',
        string $deviceName = '',
        string $platform = ''
    ): array {
        $fullName = $this->validateFullName($rawName);
        $email = $this->validateEmail($rawEmail);
        $password = $this->validateSignUpPassword($rawPassword);

        $pdo = $this->requireDatabase();
        $this->ensureUserSessionsTable($pdo);

        $existing = $pdo->prepare('SELECT id FROM users WHERE email = :email LIMIT 1');
        $existing->execute(['email' => $email]);
        if ($existing->fetch() !== false) {
            throw new HttpException('An account with this email already exists.', 409);
        }

        $passwordHash = password_hash($password, PASSWORD_DEFAULT);

        $pdo->beginTransaction();
        try {
            $insert = $pdo->prepare(
                'INSERT INTO users (name, email, password_hash) VALUES (:name, :email, :password_hash)'
            );
            $insert->execute([
                'name' => $fullName,
                'email' => $email,
                'password_hash' => $passwordHash,
            ]);

            $userId = (int) $pdo->lastInsertId();

            $prefInsert = $pdo->prepare(
                'INSERT INTO user_preferences (user_id, preferred_language, voice_enabled) VALUES (:user_id, :lang, 1)'
            );
            $prefInsert->execute([
                'user_id' => $userId,
                'lang' => 'en-US',
            ]);

            $pdo->commit();
        } catch (PDOException $exception) {
            if ($pdo->inTransaction()) {
                $pdo->rollBack();
            }
            if ((string) $exception->getCode() === '23000') {
                throw new HttpException('An account with this email already exists.', 409);
            }
            throw $exception;
        } catch (Throwable $exception) {
            if ($pdo->inTransaction()) {
                $pdo->rollBack();
            }
            throw $exception;
        }

        $user = [
            'id' => $userId,
            'fullName' => $fullName,
            'email' => $email,
        ];

        return $this->createDeviceSessionResponse(
            $pdo,
            $user,
            $deviceId,
            $deviceName,
            $platform
        );
    }

    /**
     * Authenticates an existing user and issues device-scoped access + refresh tokens.
     *
     * @return array{
     *   user: array{id: int, fullName: string, email: string},
     *   token: string,
     *   accessToken: string,
     *   refreshToken: string,
     *   expiresIn: int,
     *   refreshExpiresIn: int,
     *   sessionId: string
     * }
     * @throws HttpException
     */
    public function login(
        string $rawEmail,
        string $rawPassword,
        string $deviceId = '',
        string $deviceName = '',
        string $platform = ''
    ): array {
        $email = $this->validateEmail($rawEmail);
        if (strlen($rawPassword) < 6) {
            throw new HttpException('Password must be at least 6 characters.', 422);
        }

        $pdo = $this->requireDatabase();
        $this->ensureUserSessionsTable($pdo);

        $stmt = $pdo->prepare(
            'SELECT id, name, email, password_hash FROM users WHERE email = :email LIMIT 1'
        );
        $stmt->execute(['email' => $email]);
        $row = $stmt->fetch();

        if (!is_array($row) || !password_verify($rawPassword, (string) ($row['password_hash'] ?? ''))) {
            throw new HttpException('Invalid email or password.', 401);
        }

        $user = [
            'id' => (int) $row['id'],
            'fullName' => (string) $row['name'],
            'email' => (string) $row['email'],
        ];

        return $this->createDeviceSessionResponse(
            $pdo,
            $user,
            $deviceId,
            $deviceName,
            $platform
        );
    }

    /**
     * Validates a refresh token, rotates it atomically for the current device,
     * and returns fresh access + refresh tokens without invalidating other devices.
     *
     * @return array{
     *   user: array{id: int, fullName: string, email: string},
     *   token: string,
     *   accessToken: string,
     *   refreshToken: string,
     *   expiresIn: int,
     *   refreshExpiresIn: int,
     *   sessionId: string
     * }
     * @throws HttpException
     */
    public function refreshSession(string $rawRefreshToken, string $deviceId = ''): array
    {
        $cleanToken = trim($rawRefreshToken);
        if ($cleanToken === '' || strlen($cleanToken) < 32) {
            throw new HttpException('Invalid refresh token.', 401);
        }

        $tokenHash = hash('sha256', $cleanToken);
        $cleanDeviceId = $this->normalizeDeviceId($deviceId);
        $pdo = $this->requireDatabase();
        $this->ensureUserSessionsTable($pdo);

        $pdo->beginTransaction();
        try {
            $stmt = $pdo->prepare(
                'SELECT s.id AS row_id, s.session_id, s.user_id, s.device_id, s.expires_at, s.revoked_at,
                        u.name, u.email
                 FROM user_sessions s
                 INNER JOIN users u ON u.id = s.user_id
                 WHERE s.refresh_token_hash = :token_hash
                 LIMIT 1
                 FOR UPDATE'
            );
            $stmt->execute(['token_hash' => $tokenHash]);
            $row = $stmt->fetch();

            if (!is_array($row)) {
                $pdo->rollBack();
                throw new HttpException('Session not found or invalidated. Please sign in again.', 401);
            }

            if ($row['revoked_at'] !== null) {
                $pdo->rollBack();
                throw new HttpException('Session has been signed out. Please sign in again.', 401);
            }

            $expiresTimestamp = strtotime((string) $row['expires_at'] . ' UTC');
            if ($expiresTimestamp === false || $expiresTimestamp < time()) {
                $revokeStmt = $pdo->prepare(
                    'UPDATE user_sessions SET revoked_at = :revoked_at WHERE id = :id'
                );
                $revokeStmt->execute([
                    'revoked_at' => gmdate('Y-m-d H:i:s'),
                    'id' => (int) $row['row_id'],
                ]);
                $pdo->commit();
                throw new HttpException('Your session expired. Please sign in again.', 401);
            }

            $storedDeviceId = trim((string) ($row['device_id'] ?? ''));
            if ($storedDeviceId !== '' && $cleanDeviceId !== '' && !hash_equals($storedDeviceId, $cleanDeviceId)) {
                $revokeStmt = $pdo->prepare(
                    'UPDATE user_sessions SET revoked_at = :revoked_at WHERE id = :id'
                );
                $revokeStmt->execute([
                    'revoked_at' => gmdate('Y-m-d H:i:s'),
                    'id' => (int) $row['row_id'],
                ]);
                $pdo->commit();
                throw new HttpException('Session does not match this device. Please sign in again.', 401);
            }

            $newRefreshToken = bin2hex(random_bytes(32));
            $newRefreshHash = hash('sha256', $newRefreshToken);
            $nowUtc = gmdate('Y-m-d H:i:s');
            $newExpiresAt = gmdate('Y-m-d H:i:s', time() + self::REFRESH_TOKEN_TTL_SECONDS);

            $update = $pdo->prepare(
                'UPDATE user_sessions
                 SET refresh_token_hash = :new_hash,
                     expires_at = :expires_at,
                     last_used_at = :last_used_at
                 WHERE id = :id'
            );
            $update->execute([
                'new_hash' => $newRefreshHash,
                'expires_at' => $newExpiresAt,
                'last_used_at' => $nowUtc,
                'id' => (int) $row['row_id'],
            ]);

            $pdo->commit();

            $user = [
                'id' => (int) $row['user_id'],
                'fullName' => (string) $row['name'],
                'email' => (string) $row['email'],
            ];
            $sessionId = (string) $row['session_id'];
            $accessToken = $this->issueToken($user, $sessionId);
            $this->cacheVerifiedSession($sessionId, $user);

            return [
                'user' => $user,
                'token' => $accessToken,
                'accessToken' => $accessToken,
                'refreshToken' => $newRefreshToken,
                'expiresIn' => self::ACCESS_TOKEN_TTL_SECONDS,
                'refreshExpiresIn' => self::REFRESH_TOKEN_TTL_SECONDS,
                'sessionId' => $sessionId,
            ];
        } catch (HttpException $exception) {
            if ($pdo->inTransaction()) {
                $pdo->rollBack();
            }
            throw $exception;
        } catch (Throwable $exception) {
            if ($pdo->inTransaction()) {
                $pdo->rollBack();
            }
            throw $exception;
        }
    }

    /**
     * Revokes only the current device's session without affecting other signed-in devices.
     */
    public function logoutSession(?string $accessToken, ?string $refreshToken): void
    {
        $pdo = $this->requireDatabase();
        $this->ensureUserSessionsTable($pdo);

        $revokedAny = false;
        $revokedSid = '';
        $nowUtc = gmdate('Y-m-d H:i:s');
        if (is_string($refreshToken) && trim($refreshToken) !== '') {
            $tokenHash = hash('sha256', trim($refreshToken));
            $findSid = $pdo->prepare(
                'SELECT session_id FROM user_sessions WHERE refresh_token_hash = :hash LIMIT 1'
            );
            $findSid->execute(['hash' => $tokenHash]);
            $sidRow = $findSid->fetch();
            if (is_array($sidRow) && is_string($sidRow['session_id'] ?? null)) {
                $revokedSid = trim($sidRow['session_id']);
            }
            $stmt = $pdo->prepare(
                'UPDATE user_sessions SET revoked_at = COALESCE(revoked_at, :revoked_at) WHERE refresh_token_hash = :hash'
            );
            $stmt->execute([
                'revoked_at' => $nowUtc,
                'hash' => $tokenHash,
            ]);
            $revokedAny = $stmt->rowCount() > 0;
        }

        if (is_string($accessToken) && trim($accessToken) !== '') {
            try {
                $claims = $this->verifyToken($accessToken, allowExpired: true);
                $sid = is_string($claims['sid'] ?? null) ? trim((string) $claims['sid']) : '';
                if ($revokedSid === '' && $sid !== '') {
                    $revokedSid = $sid;
                }
                $userId = (int) ($claims['sub'] ?? 0);
                if (!$revokedAny && $sid !== '' && $userId > 0) {
                    $stmt = $pdo->prepare(
                        'UPDATE user_sessions SET revoked_at = COALESCE(revoked_at, :revoked_at) WHERE session_id = :sid AND user_id = :user_id'
                    );
                    $stmt->execute([
                        'revoked_at' => $nowUtc,
                        'sid' => $sid,
                        'user_id' => $userId,
                    ]);
                }
            } catch (HttpException) {
                // Ignore invalid access token during logout cleanup.
            }
        }

        if ($revokedSid !== '') {
            $this->evictCachedSession($revokedSid);
        }
    }

    /**
     * Verifies a Bearer token and returns the active user record from MySQL.
     *
     * @return array{id: int, fullName: string, email: string, sessionId?: string}
     * @throws HttpException
     */
    public function authenticateToken(string $token, bool $allowSessionCache = false): array
    {
        $claims = $this->verifyToken($token);
        $userId = (int) ($claims['sub'] ?? 0);
        if ($userId <= 0) {
            throw new HttpException('Invalid authentication token.', 401);
        }
        $sessionId = is_string($claims['sid'] ?? null) ? trim((string) $claims['sid']) : '';

        if ($allowSessionCache && $sessionId !== '') {
            $cached = $this->readCachedSession($sessionId, $userId);
            if ($cached !== null) {
                return $cached;
            }
        }

        $pdo = $this->requireDatabase();

        if ($sessionId !== '') {
            $stmt = $pdo->prepare(
                'SELECT u.id, u.name, u.email, s.session_id, s.revoked_at, s.expires_at
                 FROM users u
                 LEFT JOIN user_sessions s ON s.session_id = :sid AND s.user_id = u.id
                 WHERE u.id = :id
                 LIMIT 1'
            );
            $stmt->execute([
                'sid' => $sessionId,
                'id' => $userId,
            ]);
            $row = $stmt->fetch();

            if (!is_array($row)) {
                throw new HttpException('Account no longer exists.', 401);
            }
            if (empty($row['session_id'])) {
                $this->evictCachedSession($sessionId);
                throw new HttpException('Session is no longer active. Please sign in again.', 401);
            }
            if ($row['revoked_at'] !== null) {
                $this->evictCachedSession($sessionId);
                throw new HttpException('Session has been signed out. Please sign in again.', 401);
            }
            $refreshExp = strtotime((string) $row['expires_at'] . ' UTC');
            if ($refreshExp !== false && $refreshExp < time()) {
                $this->evictCachedSession($sessionId);
                throw new HttpException('Session has expired. Please sign in again.', 401);
            }

            $user = [
                'id' => (int) $row['id'],
                'fullName' => (string) $row['name'],
                'email' => (string) $row['email'],
                'sessionId' => $sessionId,
            ];
            $this->cacheVerifiedSession($sessionId, $user);

            return $user;
        }

        $stmt = $pdo->prepare('SELECT id, name, email FROM users WHERE id = :id LIMIT 1');
        $stmt->execute(['id' => $userId]);
        $row = $stmt->fetch();

        if (!is_array($row)) {
            throw new HttpException('Account no longer exists.', 401);
        }

        return [
            'id' => (int) $row['id'],
            'fullName' => (string) $row['name'],
            'email' => (string) $row['email'],
        ];
    }

    /**
     * Records a 30-minute SHA-256 hashed password reset token if the email exists.
     *
     * @throws HttpException
     */
    public function requestPasswordReset(string $rawEmail): void
    {
        $email = $this->validateEmail($rawEmail);
        $pdo = $this->requireDatabase();

        $stmt = $pdo->prepare('SELECT id FROM users WHERE email = :email LIMIT 1');
        $stmt->execute(['email' => $email]);
        $user = $stmt->fetch();
        if (!is_array($user)) {
            return;
        }

        $this->ensurePasswordResetsTable($pdo);

        $rawToken = bin2hex(random_bytes(32));
        $tokenHash = hash('sha256', $rawToken);
        $expiresAt = gmdate('Y-m-d H:i:s', time() + 1800);

        $insert = $pdo->prepare(
            'INSERT INTO password_resets (user_id, token_hash, expires_at) VALUES (:user_id, :token_hash, :expires_at)'
        );
        $insert->execute([
            'user_id' => (int) $user['id'],
            'token_hash' => $tokenHash,
            'expires_at' => $expiresAt,
        ]);
    }

    public function validateFullName(string $rawName): string
    {
        $name = trim(preg_replace('/\s+/', ' ', $rawName) ?? '');
        $len = function_exists('mb_strlen')
            ? mb_strlen($name, 'UTF-8')
            : (int) preg_match_all('/./u', $name);
        if ($len < 2 || $len > 120) {
            throw new HttpException('Full name must be between 2 and 120 characters.', 422);
        }
        if (preg_match('/\p{L}/u', $name) !== 1) {
            throw new HttpException('Please enter a valid full name.', 422);
        }
        return $name;
    }

    public function validateEmail(string $rawEmail): string
    {
        $email = strtolower(trim($rawEmail));
        if ($email === '' || strlen($email) > 191 || filter_var($email, FILTER_VALIDATE_EMAIL) === false) {
            throw new HttpException('Enter a valid email address (e.g. name@domain.com).', 422);
        }
        return $email;
    }

    public function validateSignUpPassword(string $password): string
    {
        if (strlen($password) < 8 || preg_match('/[A-Z]/', $password) !== 1 || preg_match('/[0-9]/', $password) !== 1) {
            throw new HttpException(
                'Password must be at least 8 characters and include an uppercase letter and a number.',
                422
            );
        }
        return $password;
    }

    /**
     * @param array{id: int, fullName: string, email: string} $user
     * @return array{
     *   user: array{id: int, fullName: string, email: string},
     *   token: string,
     *   accessToken: string,
     *   refreshToken: string,
     *   expiresIn: int,
     *   refreshExpiresIn: int,
     *   sessionId: string
     * }
     */
    private function createDeviceSessionResponse(
        PDO $pdo,
        array $user,
        string $rawDeviceId,
        string $rawDeviceName,
        string $rawPlatform
    ): array {
        $sessionId = $this->generateUuidV4();
        $refreshToken = bin2hex(random_bytes(32));
        $refreshHash = hash('sha256', $refreshToken);
        $deviceId = $this->normalizeDeviceId($rawDeviceId);
        $deviceName = $this->normalizeShortText($rawDeviceName, 120);
        $platform = $this->normalizeShortText($rawPlatform, 32);
        $nowUtc = gmdate('Y-m-d H:i:s');
        $expiresAt = gmdate('Y-m-d H:i:s', time() + self::REFRESH_TOKEN_TTL_SECONDS);

        $insert = $pdo->prepare(
            'INSERT INTO user_sessions
                (user_id, session_id, refresh_token_hash, device_id, device_name, platform, expires_at, last_used_at, created_at)
             VALUES
                (:user_id, :session_id, :refresh_token_hash, :device_id, :device_name, :platform, :expires_at, :last_used_at, :created_at)'
        );
        $insert->execute([
            'user_id' => $user['id'],
            'session_id' => $sessionId,
            'refresh_token_hash' => $refreshHash,
            'device_id' => $deviceId,
            'device_name' => $deviceName,
            'platform' => $platform,
            'expires_at' => $expiresAt,
            'last_used_at' => $nowUtc,
            'created_at' => $nowUtc,
        ]);

        $accessToken = $this->issueToken($user, $sessionId);
        $this->cacheVerifiedSession($sessionId, $user);

        return [
            'user' => $user,
            'token' => $accessToken,
            'accessToken' => $accessToken,
            'refreshToken' => $refreshToken,
            'expiresIn' => self::ACCESS_TOKEN_TTL_SECONDS,
            'refreshExpiresIn' => self::REFRESH_TOKEN_TTL_SECONDS,
            'sessionId' => $sessionId,
        ];
    }

    /**
     * @param array{id: int, fullName: string, email: string} $user
     */
    private function issueToken(array $user, string $sessionId = ''): string
    {
        $now = time();
        $header = $this->base64UrlEncode((string) json_encode([
            'alg' => 'HS256',
            'typ' => 'JWT',
        ], JSON_THROW_ON_ERROR));

        $claims = [
            'sub' => $user['id'],
            'email' => $user['email'],
            'name' => $user['fullName'],
            'iat' => $now,
            'exp' => $now + self::ACCESS_TOKEN_TTL_SECONDS,
        ];
        if ($sessionId !== '') {
            $claims['sid'] = $sessionId;
        }

        $payload = $this->base64UrlEncode((string) json_encode($claims, JSON_THROW_ON_ERROR));

        $signature = $this->base64UrlEncode(
            hash_hmac('sha256', "{$header}.{$payload}", $this->signingKey(), true)
        );

        return "{$header}.{$payload}.{$signature}";
    }

    /**
     * @return array<string, mixed>
     */
    private function verifyToken(string $token, bool $allowExpired = false): array
    {
        $parts = explode('.', $token);
        if (count($parts) !== 3) {
            throw new HttpException('Malformed authentication token.', 401);
        }

        [$header, $payload, $providedSig] = $parts;
        $expectedSig = $this->base64UrlEncode(
            hash_hmac('sha256', "{$header}.{$payload}", $this->signingKey(), true)
        );

        if (!hash_equals($expectedSig, $providedSig)) {
            throw new HttpException('Invalid token signature.', 401);
        }

        $decoded = json_decode($this->base64UrlDecode($payload), true);
        if (!is_array($decoded)) {
            throw new HttpException('Invalid token payload.', 401);
        }

        if (!$allowExpired) {
            $exp = isset($decoded['exp']) ? (int) $decoded['exp'] : 0;
            if ($exp < time()) {
                throw new HttpException('Session has expired. Please sign in again.', 401);
            }
        }

        return $decoded;
    }

    /**
     * Caches a DB-verified session for 3 minutes locally so immediate cold-start
     * `/api/auth/me` checks respond in milliseconds while HS256 JWT + logout
     * revocation remain enforced.
     *
     * @param array{id: int, fullName: string, email: string, sessionId?: string} $user
     */
    private function cacheVerifiedSession(string $sessionId, array $user): void
    {
        if ($sessionId === '') {
            return;
        }
        $file = $this->verifiedSessionCachePath();
        $map = $this->loadVerifiedSessionCache($file);
        $now = time();
        foreach ($map as $sid => $entry) {
            if (!is_array($entry) || (int) ($entry['exp'] ?? 0) <= $now) {
                unset($map[$sid]);
            }
        }
        $map[$sessionId] = [
            'exp' => $now + 180,
            'user' => [
                'id' => (int) $user['id'],
                'fullName' => (string) $user['fullName'],
                'email' => (string) $user['email'],
                'sessionId' => $sessionId,
            ],
        ];
        @file_put_contents($file, json_encode($map), LOCK_EX);
    }

    /**
     * @return array{id: int, fullName: string, email: string, sessionId?: string}|null
     */
    private function readCachedSession(string $sessionId, int $userId): ?array
    {
        $file = $this->verifiedSessionCachePath();
        $map = $this->loadVerifiedSessionCache($file);
        $entry = $map[$sessionId] ?? null;
        if (!is_array($entry) || (int) ($entry['exp'] ?? 0) <= time()) {
            return null;
        }
        $user = $entry['user'] ?? null;
        if (!is_array($user) || (int) ($user['id'] ?? 0) !== $userId) {
            return null;
        }
        return [
            'id' => (int) $user['id'],
            'fullName' => (string) ($user['fullName'] ?? ''),
            'email' => (string) ($user['email'] ?? ''),
            'sessionId' => $sessionId,
        ];
    }

    private function evictCachedSession(string $sessionId): void
    {
        if ($sessionId === '') {
            return;
        }
        $file = $this->verifiedSessionCachePath();
        $map = $this->loadVerifiedSessionCache($file);
        if (isset($map[$sessionId])) {
            unset($map[$sessionId]);
            @file_put_contents($file, json_encode($map), LOCK_EX);
        }
    }

    private function verifiedSessionCachePath(): string
    {
        return rtrim(sys_get_temp_dir(), DIRECTORY_SEPARATOR)
            . DIRECTORY_SEPARATOR
            . 'neo_verified_sessions.json';
    }

    /**
     * @return array<string, mixed>
     */
    private function loadVerifiedSessionCache(string $file): array
    {
        if (!is_file($file)) {
            return [];
        }
        $raw = @file_get_contents($file);
        if (!is_string($raw) || $raw === '') {
            return [];
        }
        $decoded = json_decode($raw, true);
        return is_array($decoded) ? $decoded : [];
    }

    private function normalizeDeviceId(string $raw): string
    {
        $clean = trim(preg_replace('/[^a-zA-Z0-9._-]/', '', $raw) ?? '');
        if ($clean === '') {
            return 'legacy-client';
        }
        return substr($clean, 0, 128);
    }

    private function normalizeShortText(string $raw, int $maxLength): ?string
    {
        $clean = trim(preg_replace('/\s+/', ' ', $raw) ?? '');
        if ($clean === '') {
            return null;
        }
        return substr($clean, 0, $maxLength);
    }

    private function generateUuidV4(): string
    {
        $bytes = random_bytes(16);
        $bytes[6] = chr((ord($bytes[6]) & 0x0f) | 0x40);
        $bytes[8] = chr((ord($bytes[8]) & 0x3f) | 0x80);
        $hex = bin2hex($bytes);
        return sprintf(
            '%s-%s-%s-%s-%s',
            substr($hex, 0, 8),
            substr($hex, 8, 4),
            substr($hex, 12, 4),
            substr($hex, 16, 4),
            substr($hex, 20, 12)
        );
    }

    private function ensureUserSessionsTable(PDO $pdo): void
    {
        if (self::$sessionsTableEnsured) {
            return;
        }
        $flagFile = rtrim(sys_get_temp_dir(), DIRECTORY_SEPARATOR)
            . DIRECTORY_SEPARATOR
            . 'neo_user_sessions_table_ok.flag';
        if (is_file($flagFile)) {
            self::$sessionsTableEnsured = true;
            return;
        }
        $pdo->exec(
            'CREATE TABLE IF NOT EXISTS user_sessions (
                id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
                user_id BIGINT UNSIGNED NOT NULL,
                session_id CHAR(36) NOT NULL,
                refresh_token_hash CHAR(64) NOT NULL,
                device_id VARCHAR(128) NOT NULL,
                device_name VARCHAR(120) NULL DEFAULT NULL,
                platform VARCHAR(32) NULL DEFAULT NULL,
                expires_at DATETIME NOT NULL,
                last_used_at DATETIME NULL DEFAULT NULL,
                revoked_at DATETIME NULL DEFAULT NULL,
                created_at DATETIME NOT NULL,
                PRIMARY KEY (id),
                UNIQUE KEY uq_user_sessions_sid (session_id),
                UNIQUE KEY uq_user_sessions_refresh (refresh_token_hash),
                KEY idx_user_sessions_user_device (user_id, device_id, revoked_at),
                KEY idx_user_sessions_expires (expires_at),
                CONSTRAINT fk_user_sessions_user
                  FOREIGN KEY (user_id) REFERENCES users (id)
                  ON DELETE CASCADE ON UPDATE CASCADE
            ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci'
        );
        self::$sessionsTableEnsured = true;
        @file_put_contents($flagFile, '1', LOCK_EX);
    }

    private function signingKey(): string
    {
        $configured = trim(Env::get('APP_SECRET', ''));
        if ($configured === '') {
            $configured = trim(Env::get('JWT_SECRET', ''));
        }
        if ($configured !== '') {
            return $configured;
        }
        // Fallback key tied to local environment when APP_SECRET/JWT_SECRET is omitted in dev.
        return hash('sha256', dirname(__DIR__, 2) . '|' . Env::get('DB_NAME', 'neo_ai_db'));
    }

    private function requireDatabase(): PDO
    {
        try {
            return Database::connection();
        } catch (Throwable $exception) {
            error_log('[Auth DB Error] ' . $exception->getMessage());
            throw new HttpException('Authentication database is currently unavailable.', 503);
        }
    }

    private function ensurePasswordResetsTable(PDO $pdo): void
    {
        $pdo->exec(
            'CREATE TABLE IF NOT EXISTS password_resets (
                id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
                user_id BIGINT UNSIGNED NOT NULL,
                token_hash CHAR(64) NOT NULL,
                expires_at TIMESTAMP NOT NULL,
                used_at TIMESTAMP NULL DEFAULT NULL,
                created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
                PRIMARY KEY (id),
                UNIQUE KEY uq_password_resets_token (token_hash),
                KEY idx_password_resets_user (user_id, expires_at),
                CONSTRAINT fk_password_resets_user
                  FOREIGN KEY (user_id) REFERENCES users (id)
                  ON DELETE CASCADE ON UPDATE CASCADE
            ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci'
        );
    }

    private function base64UrlEncode(string $data): string
    {
        return rtrim(strtr(base64_encode($data), '+/', '-_'), '=');
    }

    private function base64UrlDecode(string $data): string
    {
        $padded = strtr($data, '-_', '+/');
        $mod = strlen($padded) % 4;
        if ($mod !== 0) {
            $padded .= str_repeat('=', 4 - $mod);
        }
        $decoded = base64_decode($padded, true);
        return $decoded === false ? '' : $decoded;
    }
}
