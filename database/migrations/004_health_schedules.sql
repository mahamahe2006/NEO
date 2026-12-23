CREATE TABLE IF NOT EXISTS health_schedules (
  id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  user_id BIGINT UNSIGNED NOT NULL,
  client_id VARCHAR(100) NOT NULL,
  name VARCHAR(120) NOT NULL,
  schedule_type ENUM('bedtime', 'wake_up', 'custom') NOT NULL DEFAULT 'custom',
  scheduled_time CHAR(5) NOT NULL,
  advance_minutes SMALLINT UNSIGNED NOT NULL DEFAULT 10,
  repeat_mode VARCHAR(24) NOT NULL DEFAULT 'daily',
  repeat_days JSON NOT NULL,
  interval_hours TINYINT UNSIGNED NOT NULL DEFAULT 0,
  action_type ENUM('none', 'lock_screen') NOT NULL DEFAULT 'none',
  enabled TINYINT(1) NOT NULL DEFAULT 1,
  timezone VARCHAR(64) NOT NULL DEFAULT 'UTC',
  created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
  updated_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
  PRIMARY KEY (id),
  UNIQUE KEY uq_health_schedules_user_client (user_id, client_id),
  KEY idx_health_schedules_user_enabled (user_id, enabled),
  CONSTRAINT fk_health_schedules_user
    FOREIGN KEY (user_id) REFERENCES users (id)
    ON DELETE CASCADE ON UPDATE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;
