<?php

declare(strict_types=1);

namespace NeoAi\Services;

use JsonException;
use NeoAi\Config\Env;
use NeoAi\Core\HttpException;

/**
 * HTTP client communicating with the Kaggle-hosted FastAPI Qwen3 inference service.
 */
final class AiService
{
    private const DEFAULT_TIMEOUT_SECONDS = 60;
    private const CONNECT_TIMEOUT_SECONDS = 10;

    /**
     * Sends a prompt and optional conversation history to FastAPI POST /generate.
     *
     * @param array<int, array{role: string, content: string}> $history
     * @throws HttpException When configuration is missing, tunnel is offline, or response is invalid.
     */
    public function generateReply(
        string $message,
        array $history = [],
        int $maxNewTokens = 256,
        float $temperature = 0.7
    ): string {
        $baseUrl = rtrim(trim(Env::get('AI_SERVICE_URL', '')), '/');
        if ($baseUrl === '' || filter_var($baseUrl, FILTER_VALIDATE_URL) === false) {
            throw new HttpException(
                'AI service URL is not configured. Set AI_SERVICE_URL in backend/.env.',
                503
            );
        }

        if (!function_exists('curl_init')) {
            throw new HttpException('PHP curl extension is required for AI service calls.', 500);
        }

        $apiKey = trim(Env::get('AI_SERVICE_API_KEY', ''));
        $rawTimeout = Env::get('AI_SERVICE_TIMEOUT', (string) self::DEFAULT_TIMEOUT_SECONDS);
        $timeout = ctype_digit($rawTimeout) && (int) $rawTimeout > 0
            ? (int) $rawTimeout
            : self::DEFAULT_TIMEOUT_SECONDS;

        $endpoint = $baseUrl . '/generate';

        try {
            $payload = json_encode([
                'prompt' => $message,
                'history' => array_values($history),
                'max_new_tokens' => $maxNewTokens,
                'temperature' => $temperature,
            ], JSON_UNESCAPED_UNICODE | JSON_THROW_ON_ERROR);
        } catch (JsonException) {
            throw new HttpException('Failed to encode AI request payload.', 400);
        }

        $headers = [
            'Content-Type: application/json',
            'Accept: application/json',
        ];
        if ($apiKey !== '') {
            $headers[] = 'X-API-Key: ' . $apiKey;
        }

        $ch = curl_init($endpoint);
        if ($ch === false) {
            throw new HttpException('Unable to initialize HTTP client for AI service.', 500);
        }

        curl_setopt_array($ch, [
            CURLOPT_POST => true,
            CURLOPT_POSTFIELDS => $payload,
            CURLOPT_HTTPHEADER => $headers,
            CURLOPT_RETURNTRANSFER => true,
            CURLOPT_CONNECTTIMEOUT => self::CONNECT_TIMEOUT_SECONDS,
            CURLOPT_TIMEOUT => $timeout,
        ]);

        $rawResponse = curl_exec($ch);
        $curlErrno = curl_errno($ch);
        $curlError = curl_error($ch);
        $statusCode = (int) curl_getinfo($ch, CURLINFO_HTTP_CODE);
        curl_close($ch);

        if ($rawResponse === false || $curlErrno !== 0) {
            if ($curlErrno === CURLE_OPERATION_TIMEDOUT) {
                throw new HttpException(
                    'AI inference service timed out waiting for a response.',
                    504
                );
            }
            $detail = $curlError !== '' ? $curlError : 'Connection failed';
            throw new HttpException(
                "AI inference tunnel is unreachable ({$detail}).",
                503
            );
        }

        if ($statusCode === 401 || $statusCode === 403) {
            throw new HttpException(
                'AI service rejected authentication (invalid AI_SERVICE_API_KEY).',
                502
            );
        }

        if ($statusCode === 502 || $statusCode === 530) {
            throw new HttpException(
                "Kaggle inference tunnel is offline or unavailable (HTTP {$statusCode}).",
                503
            );
        }

        try {
            $decoded = json_decode((string) $rawResponse, true, 512, JSON_THROW_ON_ERROR);
        } catch (JsonException) {
            throw new HttpException(
                "Invalid JSON response received from AI service (HTTP {$statusCode}).",
                502
            );
        }

        if (!is_array($decoded)) {
            throw new HttpException('Unexpected response structure from AI service.', 502);
        }

        if ($statusCode < 200 || $statusCode >= 300) {
            $remoteDetail = isset($decoded['detail']) && is_string($decoded['detail'])
                ? $decoded['detail']
                : 'AI service returned an error';
            throw new HttpException(
                "AI service error (HTTP {$statusCode}): {$remoteDetail}",
                502
            );
        }

        $reply = $decoded['reply'] ?? $decoded['response'] ?? null;
        if (!is_string($reply) || trim($reply) === '') {
            throw new HttpException('AI service returned an empty reply.', 502);
        }

        return trim($reply);
    }
}
