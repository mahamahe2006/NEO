<?php

declare(strict_types=1);

namespace NeoAi\Core;

/**
 * Helper for emitting consistent JSON HTTP responses.
 */
final class Response
{
    /**
     * Sends a JSON response with the given HTTP status code.
     *
     * @param array<string, mixed> $payload
     */
    public static function json(array $payload, int $status = 200): void
    {
        if (!headers_sent()) {
            http_response_code($status);
            header('Content-Type: application/json; charset=utf-8');
        }

        echo json_encode(
            $payload,
            JSON_UNESCAPED_SLASHES | JSON_UNESCAPED_UNICODE | JSON_THROW_ON_ERROR
        );
    }
}
