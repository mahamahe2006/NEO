<?php

declare(strict_types=1);

namespace NeoAi\Config;

/**
 * Lightweight zero-dependency loader for .env configuration files.
 */
final class Env
{
    /** @var array<string, true> */
    private static array $envLoadedKeys = [];

    /**
     * Loads KEY=VALUE pairs from a .env file without overriding pre-existing
     * OS/runtime variables, while refreshing keys previously loaded from .env.
     */
    public static function load(string $filePath): void
    {
        if (!is_file($filePath) || !is_readable($filePath)) {
            return;
        }

        $lines = file($filePath, FILE_IGNORE_NEW_LINES | FILE_SKIP_EMPTY_LINES);
        if ($lines === false) {
            return;
        }

        foreach ($lines as $rawLine) {
            $line = trim($rawLine);
            if ($line === '' || str_starts_with($line, '#')) {
                continue;
            }

            if (str_starts_with($line, 'export ')) {
                $line = trim(substr($line, 7));
            }

            $equalsPos = strpos($line, '=');
            if ($equalsPos === false) {
                continue;
            }

            $key = trim(substr($line, 0, $equalsPos));
            if ($key === '') {
                continue;
            }

            $alreadyDefined = array_key_exists($key, $_ENV) || array_key_exists($key, $_SERVER) || getenv($key) !== false;
            // Do not overwrite variables injected externally by the OS/runtime.
            if ($alreadyDefined && !isset(self::$envLoadedKeys[$key])) {
                continue;
            }

            $value = trim(substr($line, $equalsPos + 1));
            $value = self::unquote($value);

            self::$envLoadedKeys[$key] = true;
            $_ENV[$key] = $value;
            $_SERVER[$key] = $value;
            putenv("{$key}={$value}");
        }
    }

    /**
     * Reads an environment variable with an optional fallback value.
     */
    public static function get(string $key, string $default = ''): string
    {
        if (array_key_exists($key, $_ENV)) {
            return (string) $_ENV[$key];
        }
        if (array_key_exists($key, $_SERVER)) {
            return (string) $_SERVER[$key];
        }
        $val = getenv($key);
        return $val === false ? $default : (string) $val;
    }

    private static function unquote(string $value): string
    {
        $len = strlen($value);
        if ($len >= 2) {
            $first = $value[0];
            $last = $value[$len - 1];
            if (($first === '"' && $last === '"') || ($first === "'" && $last === "'")) {
                return substr($value, 1, -1);
            }
        }
        return $value;
    }
}
