<?php

declare(strict_types=1);

namespace NeoAi\Core;

use JsonException;

/**
 * Represents a normalized incoming HTTP request with safe JSON body parsing.
 */
final class Request
{
    private const MAX_BODY_BYTES = 6291456; // 6 MB (supports base64 PDF/DOCX uploads)
    private const MAX_MULTIPART_BYTES = 12582912; // 12 MB (supports direct /api/chat/file uploads)

    /**
     * @param array<string, string> $query
     * @param array<string, mixed>  $body
     * @param array<string, string> $params
     */
    public function __construct(
        public readonly string $method,
        public readonly string $path,
        public readonly array $query,
        public readonly array $body,
        public readonly ?string $authorizationHeader = null,
        public readonly array $params = []
    ) {
    }

    /**
     * Returns a clone of the request with extracted route parameters.
     *
     * @param array<string, string> $params
     */
    public function withParams(array $params): self
    {
        return new self(
            $this->method,
            $this->path,
            $this->query,
            $this->body,
            $this->authorizationHeader,
            $params
        );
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
        $authHeader = self::extractAuthorizationHeader();

        return new self($method, $path, $query, $body, $authHeader);
    }

    /**
     * Extracts a Bearer token from the Authorization header when present.
     */
    public function bearerToken(): ?string
    {
        if ($this->authorizationHeader === null) {
            return null;
        }
        if (preg_match('/^Bearer\s+(.+)$/i', trim($this->authorizationHeader), $matches) !== 1) {
            return null;
        }
        $token = trim($matches[1]);
        return $token !== '' ? $token : null;
    }

    private static function extractAuthorizationHeader(): ?string
    {
        $raw = $_SERVER['HTTP_AUTHORIZATION'] ?? $_SERVER['REDIRECT_HTTP_AUTHORIZATION'] ?? null;
        if (is_string($raw) && trim($raw) !== '') {
            return trim($raw);
        }
        if (function_exists('getallheaders')) {
            $headers = getallheaders();
            if (is_array($headers)) {
                foreach ($headers as $name => $value) {
                    if (is_string($name) && strcasecmp($name, 'Authorization') === 0 && is_string($value)) {
                        return trim($value);
                    }
                }
            }
        }
        return null;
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

        $contentType = strtolower((string) ($_SERVER['CONTENT_TYPE'] ?? ''));
        $isMultipart = str_contains($contentType, 'multipart/form-data');
        $contentLength = isset($_SERVER['CONTENT_LENGTH']) ? (int) $_SERVER['CONTENT_LENGTH'] : 0;
        $limit = $isMultipart ? self::MAX_MULTIPART_BYTES : self::MAX_BODY_BYTES;
        if ($contentLength > $limit) {
            throw new HttpException('Payload too large', 413);
        }

        if ($isMultipart) {
            $multipartBody = [];
            foreach ($_POST as $key => $value) {
                if (is_string($key)) {
                    $multipartBody[$key] = $value;
                }
            }
            return $multipartBody;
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
