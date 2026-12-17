-- Adds user_personal_info table linked 1:1 with users for database-backed personal profile context.

CREATE TABLE IF NOT EXISTS user_personal_info (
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
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;
