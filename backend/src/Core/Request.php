<?php

declare(strict_types=1);

namespace NeoAi\Core;

use JsonException;

/**
 * Represents a normalized incoming HTTP request with safe JSON body parsing.
 */
final class Request
{
    private const MAX_BODY_BYTES = 1048576; // 1 MB

    /**
     * @param array<string, string> $query
     * @param array<string, mixed>  $body
     */
    public function __construct(
        public readonly string $method,
        public readonly string $path,
        public readonly array $query,
        public readonly array $body
    ) {
    }

    /**
     * Builds a Request instance from PHP superglobals and php://input.
     *
     * @throws HttpException When payload exceeds 1 MB or contains invalid JSON.
     */
    public static function capture(): self
    {
        $method = strtoupper((string) ($_SERVER['REQUEST_METHOD'] ?? 'GET'));
        $rawUri = (string) ($_SERVER['REQUEST_URI'] ?? '/');
        $parsedPath = parse_url($rawUri, PHP_URL_PATH);
        $path = self::normalizePath(is_string($parsedPath) ? $parsedPath : '/');

        $query = [];
        foreach ($_GET as $key => $value) {
            if (is_string($key) && is_scalar($value)) {
                $query[$key] = (string) $value;
            }
        }

        $body = self::parseJsonBody($method);

        return new self($method, $path, $query, $body);
    }

    public static function normalizePath(string $path): string
    {
        $trimmed = '/' . trim($path, '/');
        return $trimmed === '//' ? '/' : $trimmed;
    }

    /**
     * @return array<string, mixed>
     */
    private static function parseJsonBody(string $method): array
    {
        if (!in_array($method, ['POST', 'PUT', 'PATCH', 'DELETE'], true)) {
            return [];
        }

        $contentLength = isset($_SERVER['CONTENT_LENGTH']) ? (int) $_SERVER['CONTENT_LENGTH'] : 0;
        if ($contentLength > self::MAX_BODY_BYTES) {
            throw new HttpException('Payload too large', 413);
        }

        $rawBody = file_get_contents('php://input');
        if ($rawBody === false || trim($rawBody) === '') {
            return [];
        }

        if (strlen($rawBody) > self::MAX_BODY_BYTES) {
            throw new HttpException('Payload too large', 413);
        }

        try {
            $decoded = json_decode($rawBody, true, 512, JSON_THROW_ON_ERROR);
        } catch (JsonException) {
            throw new HttpException('Invalid JSON payload', 400);
        }

        if (!is_array($decoded)) {
            throw new HttpException('Invalid JSON payload', 400);
        }

        return $decoded;
    }
}
