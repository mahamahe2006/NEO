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
 * Handles user registration, password verification, stateless HMAC-SHA256
 * bearer tokens, and password reset requests backed by MySQL.
 */
final class AuthService
{
    private const TOKEN_TTL_SECONDS = 604800; // 7 days

    /**
     * Registers a new user in MySQL and returns ['user' => ..., 'token' => ...].
     *
     * @return array{user: array{id: int, fullName: string, email: string}, token: string}
     * @throws HttpException
     */
    public function register(string $rawName, string $rawEmail, string $rawPassword): array
    {
        $fullName = $this->validateFullName($rawName);
        $email = $this->validateEmail($rawEmail);
        $password = $this->validateSignUpPassword($rawPassword);

        $pdo = $this->requireDatabase();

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

        return [
            'user' => $user,
            'token' => $this->issueToken($user),
        ];
    }

    /**
     * Authenticates an existing user and returns ['user' => ..., 'token' => ...].
     *
     * @return array{user: array{id: int, fullName: string, email: string}, token: string}
     * @throws HttpException
     */
    public function login(string $rawEmail, string $rawPassword): array
    {
        $email = $this->validateEmail($rawEmail);
        if (strlen($rawPassword) < 6) {
            throw new HttpException('Password must be at least 6 characters.', 422);
        }

        $pdo = $this->requireDatabase();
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

        return [
            'user' => $user,
            'token' => $this->issueToken($user),
        ];
    }

    /**
     * Verifies a Bearer token and returns the active user record from MySQL.
     *
     * @return array{id: int, fullName: string, email: string}
     * @throws HttpException
     */
    public function authenticateToken(string $token): array
    {
        $claims = $this->verifyToken($token);
        $userId = (int) ($claims['sub'] ?? 0);
        if ($userId <= 0) {
            throw new HttpException('Invalid authentication token.', 401);
        }

        $pdo = $this->requireDatabase();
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
     */
    private function issueToken(array $user): string
    {
        $now = time();
        $header = $this->base64UrlEncode((string) json_encode([
            'alg' => 'HS256',
            'typ' => 'JWT',
        ], JSON_THROW_ON_ERROR));

        $payload = $this->base64UrlEncode((string) json_encode([
            'sub' => $user['id'],
            'email' => $user['email'],
            'name' => $user['fullName'],
            'iat' => $now,
            'exp' => $now + self::TOKEN_TTL_SECONDS,
        ], JSON_THROW_ON_ERROR));

        $signature = $this->base64UrlEncode(
            hash_hmac('sha256', "{$header}.{$payload}", $this->signingKey(), true)
        );

        return "{$header}.{$payload}.{$signature}";
    }

    /**
     * @return array<string, mixed>
     */
    private function verifyToken(string $token): array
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

        $exp = isset($decoded['exp']) ? (int) $decoded['exp'] : 0;
        if ($exp < time()) {
            throw new HttpException('Session has expired. Please sign in again.', 401);
        }

        return $decoded;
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
