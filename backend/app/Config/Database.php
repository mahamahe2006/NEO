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

    /**
     * Returns a shared PDO instance configured for safe MySQL access.
     * Uses persistent pooling and auto-reconnects if idle TCP sockets drop (error 2006).
     */
    public static function connection(): PDO
    {
        if (self::$connection instanceof PDO) {
            return self::$connection;
        }

        self::$connection = self::createConnection();
        try {
            self::$connection->query('SELECT 1');
        } catch (\Throwable) {
            self::$connection = self::createConnection();
        }

        return self::$connection;
    }

    /**
     * Forces a fresh MySQL connection after a dropped/idle socket error.
     */
    public static function reconnect(): PDO
    {
        self::$connection = null;
        self::$connection = self::createConnection(persistent: false);
        return self::$connection;
    }

    private static function createConnection(bool $persistent = true): PDO
    {
        $host = Env::get('DB_HOST', 'localhost');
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
