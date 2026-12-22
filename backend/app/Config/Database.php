<?php

declare(strict_types=1);

namespace NeoAi\Config;

use PDO;

/**
 * Manages the lazy PDO MySQL connection and health verification queries.
 */
final class Database
{
    private static ?PDO $connection = null;
    private static bool $forceFreshConnection = false;

    /**
     * Resolves remote DB hostnames to IPv4 once every 5 minutes so Windows
     * mysqlnd avoids repeated multi-second AAAA/DNS lookups per request.
     */
    private static function resolveHostFast(string $host): string
    {
        $clean = trim($host);
        if ($clean === '' || $clean === 'localhost' || filter_var($clean, FILTER_VALIDATE_IP) !== false) {
            return $clean;
        }

        $cacheFile = rtrim(sys_get_temp_dir(), DIRECTORY_SEPARATOR)
            . DIRECTORY_SEPARATOR
            . 'neo_db_host_' . md5($clean) . '.json';

        if (is_file($cacheFile)) {
            $raw = @file_get_contents($cacheFile);
            if (is_string($raw) && $raw !== '') {
                $decoded = json_decode($raw, true);
                if (
                    is_array($decoded) &&
                    isset($decoded['ip'], $decoded['expiresAt']) &&
                    is_string($decoded['ip']) &&
                    filter_var($decoded['ip'], FILTER_VALIDATE_IP, FILTER_FLAG_IPV4) !== false &&
                    (int) $decoded['expiresAt'] > time()
                ) {
                    return $decoded['ip'];
                }
            }
        }

        $resolved = @gethostbyname($clean);
        if (is_string($resolved) && $resolved !== $clean && filter_var($resolved, FILTER_VALIDATE_IP, FILTER_FLAG_IPV4) !== false) {
            @file_put_contents(
                $cacheFile,
                json_encode(['ip' => $resolved, 'expiresAt' => time() + 300]),
                LOCK_EX
            );
            return $resolved;
        }

        return $clean;
    }

    /**
     * Returns a shared PDO instance configured for safe MySQL access.
     * Uses persistent pooling across requests and supports Database::reconnect() on dropped sockets.
     */
    public static function connection(): PDO
    {
        if (self::$connection instanceof PDO) {
            return self::$connection;
        }

        $usePersistent = !self::$forceFreshConnection;
        self::$forceFreshConnection = false;

        try {
            self::$connection = self::createConnection(persistent: $usePersistent);
        } catch (\Throwable $e) {
            if ($usePersistent) {
                self::$connection = self::createConnection(persistent: false);
            } else {
                throw $e;
            }
        }

        return self::$connection;
    }

    /**
     * Drops any stale PDO connection (e.g., after a long AI wait hit MySQL
     * wait_timeout / 2006) and opens a fresh non-persistent connection.
     */
    public static function reconnect(): PDO
    {
        self::$connection = null;
        self::$forceFreshConnection = true;
        return self::connection();
    }

    private static function createConnection(bool $persistent = true): PDO
    {
        $rawHost = Env::get('DB_HOST', 'localhost');
        $host = self::resolveHostFast($rawHost);
        $rawPort = Env::get('DB_PORT', '3306');
        $port = ctype_digit($rawPort) ? (int) $rawPort : 3306;
        $dbName = Env::get('DB_NAME', 'neo_ai_db');
        $user = Env::get('DB_USER', 'root');
        $password = Env::get('DB_PASSWORD', '');

        $dsn = sprintf(
            'mysql:host=%s;port=%d;dbname=%s;charset=utf8mb4',
            $host,
            $port,
            $dbName
        );

        return new PDO($dsn, $user, $password, [
            PDO::ATTR_ERRMODE => PDO::ERRMODE_EXCEPTION,
            PDO::ATTR_DEFAULT_FETCH_MODE => PDO::FETCH_ASSOC,
            PDO::ATTR_EMULATE_PREPARES => false,
            PDO::ATTR_TIMEOUT => 4,
            PDO::ATTR_PERSISTENT => $persistent,
        ]);
    }

    /**
     * Verifies MySQL connectivity by executing a lightweight SELECT 1 query.
     * Throws a PDOException if the database cannot be reached.
     */
    public static function checkConnection(): void
    {
        self::connection()->query('SELECT 1');
    }
}
