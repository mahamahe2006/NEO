<?php

declare(strict_types=1);

namespace NeoAi\Services;

use NeoAi\Config\Database;
use NeoAi\Core\HttpException;
use PDO;
use Throwable;

/**
 * Reads and persists user personal information, preferences, and personal AI
 * memories in MySQL (`users`, `user_personal_info`, `user_preferences`, `user_memories`)
 * and builds grounded context for Qwen3 chat and voice responses.
 */
final class ProfileService
{
    private static bool $schemaEnsured = false;

    /**
     * Fetches the authenticated user's profile, personal info, memories, and live DB counts.
     *
     * @return array{
     *   profile: array<string, mixed>,
     *   memories: array<int, array<string, mixed>>,
     *   stats: array<string, int>
     * }
     * @throws HttpException
     */
    public function getPersonalInfo(int $userId): array
    {
        $pdo = $this->requireDatabase();
        $this->ensurePersonalInfoTable($pdo);

        $stmt = $pdo->prepare(
            'SELECT
                u.id,
                u.name,
                u.email,
                u.created_at,
                p.nickname,
                p.phone,
                p.city,
                p.occupation,
                p.date_of_birth,
                p.emergency_contact,
                p.bio,
                p.updated_at AS personal_updated_at,
                pr.preferred_language,
                pr.voice_enabled,
                pr.speech_speed
             FROM users u
             LEFT JOIN user_personal_info p ON p.user_id = u.id
             LEFT JOIN user_preferences pr ON pr.user_id = u.id
             WHERE u.id = :user_id
             LIMIT 1'
        );
        $stmt->execute(['user_id' => $userId]);
        $row = $stmt->fetch();

        if (!is_array($row)) {
            throw new HttpException('User account not found.', 404);
        }

        $memories = $this->listMemories($pdo, $userId, 40);
        $stats = $this->fetchDatabaseStats($pdo, $userId);

        return [
            'profile' => [
                'id' => (int) $row['id'],
                'fullName' => (string) $row['name'],
                'email' => (string) $row['email'],
                'nickname' => $this->nullableString($row['nickname'] ?? null),
                'phone' => $this->nullableString($row['phone'] ?? null),
                'city' => $this->nullableString($row['city'] ?? null),
                'occupation' => $this->nullableString($row['occupation'] ?? null),
                'dateOfBirth' => $this->nullableString($row['date_of_birth'] ?? null),
                'emergencyContact' => $this->nullableString($row['emergency_contact'] ?? null),
                'bio' => $this->nullableString($row['bio'] ?? null),
                'preferredLanguage' => $this->nullableString($row['preferred_language'] ?? null) ?? 'en-IN',
                'voiceEnabled' => (int) ($row['voice_enabled'] ?? 1) === 1,
                'createdAt' => (string) ($row['created_at'] ?? ''),
                'updatedAt' => (string) ($row['personal_updated_at'] ?? $row['created_at'] ?? ''),
            ],
            'memories' => $memories,
            'stats' => $stats,
        ];
    }

    /**
     * Updates user name, personal info fields, and preferred language in MySQL.
     *
     * @param array<string, mixed> $input
     * @return array{
     *   profile: array<string, mixed>,
     *   memories: array<int, array<string, mixed>>,
     *   stats: array<string, int>
     * }
     * @throws HttpException
     */
    public function updatePersonalInfo(int $userId, array $input): array
    {
        $pdo = $this->requireDatabase();
        $this->ensurePersonalInfoTable($pdo);

        $existingCheck = $pdo->prepare('SELECT id FROM users WHERE id = :id LIMIT 1');
        $existingCheck->execute(['id' => $userId]);
        if ($existingCheck->fetch() === false) {
            throw new HttpException('User account not found.', 404);
        }

        $rawName = $input['fullName'] ?? $input['name'] ?? null;
        $fullName = is_string($rawName) ? trim($rawName) : null;
        if ($fullName !== null && $fullName !== '') {
            if ($this->utf8Length($fullName) < 2 || $this->utf8Length($fullName) > 120) {
                throw new HttpException('Full name must be between 2 and 120 characters.', 422);
            }
            $nameStmt = $pdo->prepare('UPDATE users SET name = :name WHERE id = :id');
            $nameStmt->execute(['name' => $fullName, 'id' => $userId]);
        }

        $nickname = $this->sanitizeOptionalField($input['nickname'] ?? null, 120);
        $phone = $this->sanitizeOptionalField($input['phone'] ?? null, 40);
        $city = $this->sanitizeOptionalField($input['city'] ?? null, 120);
        $occupation = $this->sanitizeOptionalField($input['occupation'] ?? null, 160);
        $dob = $this->sanitizeOptionalField($input['dateOfBirth'] ?? $input['date_of_birth'] ?? null, 40);
        $emergencyContact = $this->sanitizeOptionalField(
            $input['emergencyContact'] ?? $input['emergency_contact'] ?? null,
            160
        );
        $bio = $this->sanitizeOptionalField($input['bio'] ?? null, 1500);

        $upsert = $pdo->prepare(
            'INSERT INTO user_personal_info
                (user_id, nickname, phone, city, occupation, date_of_birth, emergency_contact, bio)
             VALUES
                (:user_id, :nickname, :phone, :city, :occupation, :date_of_birth, :emergency_contact, :bio)
             ON DUPLICATE KEY UPDATE
                nickname = VALUES(nickname),
                phone = VALUES(phone),
                city = VALUES(city),
                occupation = VALUES(occupation),
                date_of_birth = VALUES(date_of_birth),
                emergency_contact = VALUES(emergency_contact),
                bio = VALUES(bio)'
        );
        $upsert->execute([
            'user_id' => $userId,
            'nickname' => $nickname,
            'phone' => $phone,
            'city' => $city,
            'occupation' => $occupation,
            'date_of_birth' => $dob,
            'emergency_contact' => $emergencyContact,
            'bio' => $bio,
        ]);

        $rawLang = $input['preferredLanguage'] ?? $input['preferred_language'] ?? null;
        if (is_string($rawLang) && trim($rawLang) !== '') {
            $lang = $this->utf8Slice(trim($rawLang), 32);
            $prefStmt = $pdo->prepare(
                'INSERT INTO user_preferences (user_id, preferred_language, voice_enabled)
                 VALUES (:user_id, :lang, 1)
                 ON DUPLICATE KEY UPDATE preferred_language = VALUES(preferred_language)'
            );
            $prefStmt->execute([
                'user_id' => $userId,
                'lang' => $lang,
            ]);
        }

        return $this->getPersonalInfo($userId);
    }

    /**
     * Saves a personal fact/memory note in MySQL `user_memories`.
     *
     * @return array{id: int, memory_text: string, category: string, created_at: string}
     * @throws HttpException
     */
    public function addMemory(int $userId, string $rawText, string $rawCategory = 'personal'): array
    {
        $text = trim(preg_replace('/\s+/u', ' ', $rawText) ?? $rawText);
        if ($text === '' || $this->utf8Length($text) < 2) {
            throw new HttpException('Memory text is required.', 422);
        }
        if ($this->utf8Length($text) > 500) {
            $text = $this->utf8Slice($text, 500);
        }

        $category = trim($rawCategory);
        if ($category === '') {
            $category = 'personal';
        }
        $category = $this->utf8Slice($category, 64);

        $pdo = $this->requireDatabase();

        $dup = $pdo->prepare(
            'SELECT id, memory_text, category, created_at
             FROM user_memories
             WHERE user_id = :user_id AND memory_text = :memory_text
             LIMIT 1'
        );
        $dup->execute([
            'user_id' => $userId,
            'memory_text' => $text,
        ]);
        $existing = $dup->fetch();
        if (is_array($existing)) {
            return [
                'id' => (int) $existing['id'],
                'memory_text' => (string) $existing['memory_text'],
                'category' => (string) $existing['category'],
                'created_at' => (string) $existing['created_at'],
            ];
        }

        $insert = $pdo->prepare(
            'INSERT INTO user_memories (user_id, memory_text, category)
             VALUES (:user_id, :memory_text, :category)'
        );
        $insert->execute([
            'user_id' => $userId,
            'memory_text' => $text,
            'category' => $category,
        ]);

        $id = (int) $pdo->lastInsertId();
        return [
            'id' => $id,
            'memory_text' => $text,
            'category' => $category,
            'created_at' => gmdate('Y-m-d H:i:s'),
        ];
    }

    /**
     * Deletes a personal memory note owned by the user.
     *
     * @throws HttpException
     */
    public function deleteMemory(int $userId, int $memoryId): void
    {
        if ($memoryId <= 0) {
            throw new HttpException('Valid memory id is required.', 422);
        }
        $pdo = $this->requireDatabase();
        $stmt = $pdo->prepare('DELETE FROM user_memories WHERE id = :id AND user_id = :user_id');
        $stmt->execute([
            'id' => $memoryId,
            'user_id' => $userId,
        ]);
        if ($stmt->rowCount() === 0) {
            throw new HttpException('Personal memory not found.', 404);
        }
    }

    /**
     * Captures explicit personal memory/profile updates spoken or typed in chat/voice
     * (e.g. "remember that my birthday is May 15", "save to my profile: I live in Coimbatore").
     */
    public function tryCapturePersonalInfoFromMessage(int $userId, string $message): ?string
    {
        $trimmed = trim($message);
        if ($trimmed === '' || str_ends_with($trimmed, '?')) {
            return null;
        }

        try {
            $pdo = $this->requireDatabase();
            $this->ensurePersonalInfoTable($pdo);

            $updatedField = null;
            if (preg_match('/^(?:please\s+)?(?:my\s+)?phone(?:\s+number)?\s+is\s+([+0-9\s()-]{6,30})$/i', $trimmed, $m) === 1) {
                $updatedField = ['col' => 'phone', 'label' => 'Phone', 'val' => trim($m[1])];
            } elseif (preg_match('/^(?:please\s+)?(?:my\s+city\s+is|i\s+live\s+in|i\s+am\s+from)\s+([a-zA-Z\s,.-]{2,80})$/i', $trimmed, $m) === 1) {
                $updatedField = ['col' => 'city', 'label' => 'City', 'val' => trim($m[1], " \t\n\r\0\x0B.,")];
            } elseif (preg_match('/^(?:please\s+)?(?:my\s+nickname\s+is|call\s+me)\s+([a-zA-Z0-9\s._-]{2,60})$/i', $trimmed, $m) === 1) {
                $val = trim($m[1], " \t\n\r\0\x0B.,");
                if (!preg_match('/\b(back|later|tomorrow|now)\b/i', $val)) {
                    $updatedField = ['col' => 'nickname', 'label' => 'Nickname', 'val' => $val];
                }
            } elseif (preg_match('/^(?:please\s+)?(?:my\s+(?:job|work|occupation|profession)\s+is|i\s+work\s+as(?:\s+an?)?)\s+([a-zA-Z0-9\s,&._-]{2,100})$/i', $trimmed, $m) === 1) {
                $updatedField = ['col' => 'occupation', 'label' => 'Occupation', 'val' => trim($m[1], " \t\n\r\0\x0B.,")];
            } elseif (preg_match('/^(?:please\s+)?(?:my\s+(?:birthday|dob|date\s+of\s+birth)\s+is)\s+([a-zA-Z0-9\s,\/-]{3,40})$/i', $trimmed, $m) === 1) {
                $updatedField = ['col' => 'date_of_birth', 'label' => 'Date of Birth', 'val' => trim($m[1], " \t\n\r\0\x0B.,")];
            }

            if ($updatedField !== null) {
                $col = $updatedField['col'];
                $sql = "INSERT INTO user_personal_info (user_id, {$col})
                        VALUES (:user_id, :val)
                        ON DUPLICATE KEY UPDATE {$col} = VALUES({$col})";
                $stmt = $pdo->prepare($sql);
                $stmt->execute([
                    'user_id' => $userId,
                    'val' => $updatedField['val'],
                ]);
                return "Saved {$updatedField['label']} ({$updatedField['val']}) to your MySQL profile.";
            }

            if (preg_match('/^(?:please\s+)?(?:remember(?:\s+that)?|save\s+(?:to\s+my\s+)?(?:personal\s+info|profile|memory)|note\s+that)\s*[:,-]?\s+(.{3,450})$/i', $trimmed, $m) === 1) {
                $fact = trim($m[1]);
                if (!preg_match('/^(?:to\s+)?(?:open|call|send|set\s+alarm|remind\s+me)\b/i', $fact)) {
                    $this->addMemory($userId, $fact, 'personal');
                    return "Saved to your MySQL personal memory: {$fact}";
                }
            }
        } catch (Throwable) {
            return null;
        }

        return null;
    }

    /**
     * Formats non-sensitive personal info + memories from MySQL for explicit profile queries.
     * Database counts are omitted unless explicitly requested ($includeStats = true).
     */
    public function buildPromptContext(int $userId, bool $includeStats = false): string
    {
        try {
            $data = $this->getPersonalInfo($userId);
        } catch (Throwable) {
            return '';
        }

        $p = $data['profile'];
        $parts = [];

        if (!empty($p['fullName'])) {
            $parts[] = 'Name: ' . $p['fullName'];
        }
        if (!empty($p['nickname'])) {
            $parts[] = 'Nickname: ' . $p['nickname'];
        }
        if (!empty($p['email'])) {
            $parts[] = 'Email: ' . $p['email'];
        }
        if (!empty($p['phone'])) {
            $parts[] = 'Phone: ' . $p['phone'];
        }
        if (!empty($p['city'])) {
            $parts[] = 'City: ' . $p['city'];
        }
        if (!empty($p['occupation'])) {
            $parts[] = 'Occupation: ' . $p['occupation'];
        }
        if (!empty($p['dateOfBirth'])) {
            $parts[] = 'Date of Birth: ' . $p['dateOfBirth'];
        }
        if (!empty($p['emergencyContact'])) {
            $parts[] = 'Emergency Contact: ' . $p['emergencyContact'];
        }
        if (!empty($p['bio'])) {
            $parts[] = 'Bio: ' . $p['bio'];
        }

        $memoryTexts = [];
        foreach (array_slice($data['memories'], 0, 12) as $mem) {
            $txt = trim((string) ($mem['memory_text'] ?? ''));
            if ($txt !== '') {
                $memoryTexts[] = $txt;
            }
        }
        if ($memoryTexts !== []) {
            $parts[] = 'Personal Notes: ' . implode(' | ', $memoryTexts);
        }

        if ($includeStats) {
            $stats = $data['stats'];
            $parts[] = sprintf(
                'DB Stats: %d conversations, %d messages, %d saved actions',
                $stats['conversationsCount'],
                $stats['messagesCount'],
                $stats['savedActionsCount']
            );
        }

        return implode('; ', $parts);
    }

    /**
     * Ensures the `user_personal_info` table exists even on fresh databases.
     */
    private function ensurePersonalInfoTable(PDO $pdo): void
    {
        if (self::$schemaEnsured) {
            return;
        }
        $pdo->exec(
            'CREATE TABLE IF NOT EXISTS user_personal_info (
                id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
                user_id BIGINT UNSIGNED NOT NULL,
                nickname VARCHAR(120) NULL DEFAULT NULL,
                phone VARCHAR(40) NULL DEFAULT NULL,
                city VARCHAR(120) NULL DEFAULT NULL,
                occupation VARCHAR(160) NULL DEFAULT NULL,
                date_of_birth VARCHAR(40) NULL DEFAULT NULL,
                emergency_contact VARCHAR(160) NULL DEFAULT NULL,
                bio TEXT NULL DEFAULT NULL,
                created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
                updated_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
                PRIMARY KEY (id),
                UNIQUE KEY uq_user_personal_info_user (user_id),
                CONSTRAINT fk_user_personal_info_user
                    FOREIGN KEY (user_id) REFERENCES users (id)
                    ON DELETE CASCADE ON UPDATE CASCADE
            ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci'
        );
        self::$schemaEnsured = true;
    }

    /**
     * @return array<int, array<string, mixed>>
     */
    private function listMemories(PDO $pdo, int $userId, int $limit = 40): array
    {
        $safeLimit = max(1, min(100, $limit));
        $stmt = $pdo->prepare(
            "SELECT id, memory_text, category, created_at
             FROM user_memories
             WHERE user_id = :user_id
             ORDER BY id DESC
             LIMIT {$safeLimit}"
        );
        $stmt->execute(['user_id' => $userId]);
        $rows = $stmt->fetchAll();

        $items = [];
        foreach ($rows as $row) {
            $items[] = [
                'id' => (int) $row['id'],
                'memory_text' => (string) $row['memory_text'],
                'category' => (string) $row['category'],
                'created_at' => (string) $row['created_at'],
            ];
        }
        return $items;
    }

    /**
     * @return array{conversationsCount: int, messagesCount: int, savedActionsCount: int}
     */
    private function fetchDatabaseStats(PDO $pdo, int $userId): array
    {
        $convStmt = $pdo->prepare('SELECT COUNT(*) FROM conversations WHERE user_id = :user_id');
        $convStmt->execute(['user_id' => $userId]);

        $msgStmt = $pdo->prepare(
            'SELECT COUNT(*)
             FROM messages m
             INNER JOIN conversations c ON c.id = m.conversation_id
             WHERE c.user_id = :user_id'
        );
        $msgStmt->execute(['user_id' => $userId]);

        $actStmt = $pdo->prepare('SELECT COUNT(*) FROM agent_actions WHERE user_id = :user_id');
        $actStmt->execute(['user_id' => $userId]);

        return [
            'conversationsCount' => (int) $convStmt->fetchColumn(),
            'messagesCount' => (int) $msgStmt->fetchColumn(),
            'savedActionsCount' => (int) $actStmt->fetchColumn(),
        ];
    }

    private function sanitizeOptionalField(mixed $raw, int $maxLength): ?string
    {
        if (!is_string($raw)) {
            return null;
        }
        $clean = trim($raw);
        if ($clean === '') {
            return null;
        }
        if ($this->utf8Length($clean) > $maxLength) {
            $clean = $this->utf8Slice($clean, $maxLength);
        }
        return $clean;
    }

    private function utf8Length(string $value): int
    {
        if (function_exists('mb_strlen')) {
            return mb_strlen($value, 'UTF-8');
        }
        if (function_exists('iconv_strlen')) {
            $len = @iconv_strlen($value, 'UTF-8');
            if (is_int($len)) {
                return $len;
            }
        }
        return strlen($value);
    }

    private function utf8Slice(string $value, int $maxLength): string
    {
        if (function_exists('mb_substr')) {
            return mb_substr($value, 0, $maxLength, 'UTF-8');
        }
        if (function_exists('iconv_substr')) {
            $slice = @iconv_substr($value, 0, $maxLength, 'UTF-8');
            if (is_string($slice)) {
                return $slice;
            }
        }
        return substr($value, 0, $maxLength);
    }

    private function nullableString(mixed $raw): ?string
    {
        if (!is_string($raw)) {
            return null;
        }
        $clean = trim($raw);
        return $clean === '' ? null : $clean;
    }

    private function requireDatabase(): PDO
    {
        try {
            return Database::connection();
        } catch (Throwable $exception) {
            error_log('[Profile DB Error] ' . $exception->getMessage());
            throw new HttpException('Database service is temporarily unavailable.', 503);
        }
    }
}
