<?php

declare(strict_types=1);

namespace NeoAi\Services;

use DateTimeZone;
use JsonException;
use NeoAi\Config\Database;
use NeoAi\Core\HttpException;
use PDO;

/**
 * Validated user-scoped Smart Health Schedule persistence in MySQL (`health_schedules`).
 * Strictly binds all queries to the authenticated user_id and deduplicates sync via `client_id`.
 */
final class HealthScheduleService
{
    private const VALID_TYPES = ['bedtime', 'wake_up', 'custom'];
    private const VALID_REPEATS = ['daily', 'weekdays', 'weekends', 'custom', 'once', 'interval'];
    private const VALID_ACTIONS = ['none', 'lock_screen'];

    private static bool $tableVerified = false;

    public function __construct(
        private readonly ?PDO $injectedPdo = null
    ) {
    }

    private function pdo(): PDO
    {
        $pdo = $this->injectedPdo ?? Database::connection();
        $this->ensureTable($pdo);
        return $pdo;
    }

    private function ensureTable(PDO $pdo): void
    {
        if (self::$tableVerified) {
            return;
        }
        $flagPath = sys_get_temp_dir() . DIRECTORY_SEPARATOR . 'neo_health_schedules_table_ok.flag';
        if ($this->injectedPdo === null && is_file($flagPath)) {
            self::$tableVerified = true;
            return;
        }

        $pdo->exec(
            'CREATE TABLE IF NOT EXISTS health_schedules (
              id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
              user_id BIGINT UNSIGNED NOT NULL,
              client_id VARCHAR(100) NOT NULL,
              name VARCHAR(120) NOT NULL,
              schedule_type ENUM(\'bedtime\', \'wake_up\', \'custom\') NOT NULL DEFAULT \'custom\',
              scheduled_time CHAR(5) NOT NULL,
              advance_minutes SMALLINT UNSIGNED NOT NULL DEFAULT 10,
              repeat_mode VARCHAR(24) NOT NULL DEFAULT \'daily\',
              repeat_days JSON NOT NULL,
              interval_hours TINYINT UNSIGNED NOT NULL DEFAULT 0,
              action_type ENUM(\'none\', \'lock_screen\') NOT NULL DEFAULT \'none\',
              enabled TINYINT(1) NOT NULL DEFAULT 1,
              timezone VARCHAR(64) NOT NULL DEFAULT \'UTC\',
              created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
              updated_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
              PRIMARY KEY (id),
              UNIQUE KEY uq_health_schedules_user_client (user_id, client_id),
              KEY idx_health_schedules_user_enabled (user_id, enabled),
              CONSTRAINT fk_health_schedules_user
                FOREIGN KEY (user_id) REFERENCES users (id)
                ON DELETE CASCADE ON UPDATE CASCADE
            ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci'
        );

        if ($this->injectedPdo === null) {
            @file_put_contents($flagPath, '1');
        }
        self::$tableVerified = true;
    }

    /**
     * @return array<int, array<string, mixed>>
     */
    public function listForUser(int $userId): array
    {
        $pdo = $this->pdo();
        $stmt = $pdo->prepare(
            'SELECT id, user_id, client_id, name, schedule_type, scheduled_time, advance_minutes,
                    repeat_mode, repeat_days, interval_hours, action_type, enabled, timezone,
                    created_at, updated_at
             FROM health_schedules
             WHERE user_id = :user_id
             ORDER BY updated_at DESC, id DESC'
        );
        $stmt->execute([':user_id' => $userId]);
        $rows = $stmt->fetchAll();

        return array_map([$this, 'formatRow'], is_array($rows) ? $rows : []);
    }

    /**
     * @param array<string, mixed> $input
     * @return array<string, mixed>
     */
    public function upsertForUser(int $userId, array $input, ?int $explicitId = null): array
    {
        $normalized = $this->validateInput($input);
        $pdo = $this->pdo();

        if ($explicitId !== null) {
            $check = $pdo->prepare(
                'SELECT id FROM health_schedules WHERE id = :id AND user_id = :user_id LIMIT 1'
            );
            $check->execute([
                ':id' => $explicitId,
                ':user_id' => $userId,
            ]);
            if ($check->fetch() === false) {
                throw new HttpException('Health schedule not found.', 404);
            }

            $update = $pdo->prepare(
                'UPDATE health_schedules
                 SET name = :name,
                     schedule_type = :schedule_type,
                     scheduled_time = :scheduled_time,
                     advance_minutes = :advance_minutes,
                     repeat_mode = :repeat_mode,
                     repeat_days = :repeat_days,
                     interval_hours = :interval_hours,
                     action_type = :action_type,
                     enabled = :enabled,
                     timezone = :timezone
                 WHERE id = :id AND user_id = :user_id'
            );
            $update->execute([
                ':name' => $normalized['name'],
                ':schedule_type' => $normalized['schedule_type'],
                ':scheduled_time' => $normalized['scheduled_time'],
                ':advance_minutes' => $normalized['advance_minutes'],
                ':repeat_mode' => $normalized['repeat_mode'],
                ':repeat_days' => $normalized['repeat_days_json'],
                ':interval_hours' => $normalized['interval_hours'],
                ':action_type' => $normalized['action_type'],
                ':enabled' => $normalized['enabled'] ? 1 : 0,
                ':timezone' => $normalized['timezone'],
                ':id' => $explicitId,
                ':user_id' => $userId,
            ]);

            return $this->findByIdForUser($userId, $explicitId);
        }

        $stmt = $pdo->prepare(
            'INSERT INTO health_schedules
                (user_id, client_id, name, schedule_type, scheduled_time, advance_minutes,
                 repeat_mode, repeat_days, interval_hours, action_type, enabled, timezone)
             VALUES
                (:user_id, :client_id, :name, :schedule_type, :scheduled_time, :advance_minutes,
                 :repeat_mode, :repeat_days, :interval_hours, :action_type, :enabled, :timezone)
             ON DUPLICATE KEY UPDATE
                name = VALUES(name),
                schedule_type = VALUES(schedule_type),
                scheduled_time = VALUES(scheduled_time),
                advance_minutes = VALUES(advance_minutes),
                repeat_mode = VALUES(repeat_mode),
                repeat_days = VALUES(repeat_days),
                interval_hours = VALUES(interval_hours),
                action_type = VALUES(action_type),
                enabled = VALUES(enabled),
                timezone = VALUES(timezone),
                updated_at = CURRENT_TIMESTAMP'
        );
        $stmt->execute([
            ':user_id' => $userId,
            ':client_id' => $normalized['client_id'],
            ':name' => $normalized['name'],
            ':schedule_type' => $normalized['schedule_type'],
            ':scheduled_time' => $normalized['scheduled_time'],
            ':advance_minutes' => $normalized['advance_minutes'],
            ':repeat_mode' => $normalized['repeat_mode'],
            ':repeat_days' => $normalized['repeat_days_json'],
            ':interval_hours' => $normalized['interval_hours'],
            ':action_type' => $normalized['action_type'],
            ':enabled' => $normalized['enabled'] ? 1 : 0,
            ':timezone' => $normalized['timezone'],
        ]);

        $find = $pdo->prepare(
            'SELECT id, user_id, client_id, name, schedule_type, scheduled_time, advance_minutes,
                    repeat_mode, repeat_days, interval_hours, action_type, enabled, timezone,
                    created_at, updated_at
             FROM health_schedules
             WHERE user_id = :user_id AND client_id = :client_id
             LIMIT 1'
        );
        $find->execute([
            ':user_id' => $userId,
            ':client_id' => $normalized['client_id'],
        ]);
        $row = $find->fetch();
        if (!is_array($row)) {
            throw new HttpException('Unable to save health schedule.', 500);
        }
        return $this->formatRow($row);
    }

    /**
     * @return array<string, mixed>
     */
    public function toggleForUser(int $userId, int $id, bool $enabled): array
    {
        $pdo = $this->pdo();
        $stmt = $pdo->prepare(
            'UPDATE health_schedules SET enabled = :enabled WHERE id = :id AND user_id = :user_id'
        );
        $stmt->execute([
            ':enabled' => $enabled ? 1 : 0,
            ':id' => $id,
            ':user_id' => $userId,
        ]);

        return $this->findByIdForUser($userId, $id);
    }

    public function deleteForUser(int $userId, int $id): void
    {
        $pdo = $this->pdo();
        $stmt = $pdo->prepare(
            'DELETE FROM health_schedules WHERE id = :id AND user_id = :user_id'
        );
        $stmt->execute([
            ':id' => $id,
            ':user_id' => $userId,
        ]);
        if ($stmt->rowCount() < 1) {
            throw new HttpException('Health schedule not found.', 404);
        }
    }

    /**
     * @return array<string, mixed>
     */
    private function findByIdForUser(int $userId, int $id): array
    {
        $pdo = $this->pdo();
        $stmt = $pdo->prepare(
            'SELECT id, user_id, client_id, name, schedule_type, scheduled_time, advance_minutes,
                    repeat_mode, repeat_days, interval_hours, action_type, enabled, timezone,
                    created_at, updated_at
             FROM health_schedules
             WHERE id = :id AND user_id = :user_id
             LIMIT 1'
        );
        $stmt->execute([
            ':id' => $id,
            ':user_id' => $userId,
        ]);
        $row = $stmt->fetch();
        if (!is_array($row)) {
            throw new HttpException('Health schedule not found.', 404);
        }
        return $this->formatRow($row);
    }

    /**
     * @param array<string, mixed> $input
     * @return array<string, mixed>
     */
    private function validateInput(array $input): array
    {
        $rawClientId = isset($input['client_id']) && is_string($input['client_id'])
            ? trim($input['client_id'])
            : '';
        if ($rawClientId === '') {
            $rawClientId = 'srv_' . bin2hex(random_bytes(8));
        }
        if (strlen($rawClientId) > 100) {
            throw new HttpException('client_id must not exceed 100 characters.', 422);
        }

        $name = isset($input['name']) && is_string($input['name']) ? trim($input['name']) : '';
        $nameLen = function_exists('mb_strlen') ? mb_strlen($name) : strlen($name);
        if ($name === '' || $nameLen > 120) {
            throw new HttpException('Schedule name must be between 1 and 120 characters.', 422);
        }

        $type = isset($input['schedule_type']) && is_string($input['schedule_type'])
            ? strtolower(trim($input['schedule_type']))
            : 'custom';
        if (!in_array($type, self::VALID_TYPES, true)) {
            throw new HttpException('Invalid schedule_type value.', 422);
        }

        $scheduledTime = isset($input['scheduled_time']) && is_string($input['scheduled_time'])
            ? trim($input['scheduled_time'])
            : '';
        if (preg_match('/^([01]\d|2[0-3]):([0-5]\d)$/', $scheduledTime) !== 1) {
            throw new HttpException('scheduled_time must match 24-hour HH:MM format.', 422);
        }

        $advanceRaw = $input['advance_minutes'] ?? 10;
        if (!is_numeric($advanceRaw)) {
            throw new HttpException('advance_minutes must be numeric.', 422);
        }
        $advance = (int) $advanceRaw;
        if ($advance < 0 || $advance > 120) {
            throw new HttpException('advance_minutes must be between 0 and 120.', 422);
        }

        $repeatMode = isset($input['repeat_mode']) && is_string($input['repeat_mode'])
            ? strtolower(trim($input['repeat_mode']))
            : 'daily';
        if (!in_array($repeatMode, self::VALID_REPEATS, true)) {
            throw new HttpException('Invalid repeat_mode value.', 422);
        }

        $rawDays = $input['repeat_days'] ?? [1, 2, 3, 4, 5, 6, 7];
        if (!is_array($rawDays)) {
            throw new HttpException('repeat_days must be an array of ISO weekdays (1-7).', 422);
        }
        $days = [];
        foreach ($rawDays as $d) {
            if (!is_numeric($d)) {
                continue;
            }
            $dayInt = (int) $d;
            if ($dayInt >= 1 && $dayInt <= 7) {
                $days[$dayInt] = $dayInt;
            }
        }
        $daysList = array_values($days);
        sort($daysList);

        $intervalRaw = $input['interval_hours'] ?? 0;
        $intervalHours = is_numeric($intervalRaw) ? (int) $intervalRaw : 0;
        if ($intervalHours < 0 || $intervalHours > 12) {
            throw new HttpException('interval_hours must be between 0 and 12.', 422);
        }

        $actionType = isset($input['action_type']) && is_string($input['action_type'])
            ? strtolower(trim($input['action_type']))
            : 'none';
        if (!in_array($actionType, self::VALID_ACTIONS, true)) {
            throw new HttpException('Invalid action_type value.', 422);
        }

        $enabled = !isset($input['enabled'])
            ? true
            : ($input['enabled'] === true || $input['enabled'] === 1 || $input['enabled'] === '1');

        $tzRaw = isset($input['timezone']) && is_string($input['timezone'])
            ? trim($input['timezone'])
            : 'UTC';
        $validZones = DateTimeZone::listIdentifiers();
        $timezone = in_array($tzRaw, $validZones, true) ? $tzRaw : 'UTC';

        try {
            $daysJson = json_encode($daysList, JSON_THROW_ON_ERROR);
        } catch (JsonException) {
            $daysJson = '[]';
        }

        return [
            'client_id' => $rawClientId,
            'name' => $name,
            'schedule_type' => $type,
            'scheduled_time' => $scheduledTime,
            'advance_minutes' => $advance,
            'repeat_mode' => $repeatMode,
            'repeat_days_json' => $daysJson,
            'interval_hours' => $intervalHours,
            'action_type' => $actionType,
            'enabled' => $enabled,
            'timezone' => $timezone,
        ];
    }

    /**
     * @param array<string, mixed> $row
     * @return array<string, mixed>
     */
    private function formatRow(array $row): array
    {
        $days = [];
        if (isset($row['repeat_days']) && is_string($row['repeat_days'])) {
            $decoded = json_decode($row['repeat_days'], true);
            if (is_array($decoded)) {
                $days = array_values(array_map('intval', $decoded));
            }
        }

        return [
            'id' => (int) $row['id'],
            'user_id' => (int) $row['user_id'],
            'client_id' => (string) $row['client_id'],
            'name' => (string) $row['name'],
            'schedule_type' => (string) $row['schedule_type'],
            'scheduled_time' => (string) $row['scheduled_time'],
            'advance_minutes' => (int) $row['advance_minutes'],
            'repeat_mode' => (string) $row['repeat_mode'],
            'repeat_days' => $days,
            'interval_hours' => (int) $row['interval_hours'],
            'action_type' => (string) $row['action_type'],
            'enabled' => ((int) $row['enabled']) === 1,
            'timezone' => (string) $row['timezone'],
            'created_at' => (string) $row['created_at'],
            'updated_at' => (string) $row['updated_at'],
        ];
    }
}
