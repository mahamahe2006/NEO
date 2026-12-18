<?php

declare(strict_types=1);

namespace NeoAi\Services;

use JsonException;
use NeoAi\Config\CaBundle;
use NeoAi\Config\Env;
use NeoAi\Core\HttpException;

/**
 * HTTP client communicating with the Kaggle-hosted FastAPI inference service.
 * Supports `/generate`, `/api/agent/process`, and `/chat` FastAPI endpoints.
 */
final class AiService
{
    private const DEFAULT_TIMEOUT_SECONDS = 30;
    private const CONNECT_TIMEOUT_SECONDS = 6;

    /** @var array<string, string> */
    private static array $preferredEndpoint = [];

    /**
     * Sends a prompt and optional conversation history to the configured AI service.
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
        $result = $this->generateAgentResult($message, $history, 'auto', 'default_session', $maxNewTokens, $temperature);
        return $result['reply'];
    }

    /**
     * Calls the AI inference service and returns full structured reply + optional remote action/language.
     *
     * @param array<int, array{role: string, content: string}> $history
     * @return array{
     *   reply: string,
     *   detected_lang: string,
     *   remote_action: mixed,
     *   requires_approval: bool,
     *   audio_base64: ?string
     * }
     * @throws HttpException When configuration is missing, tunnel is offline, or response is invalid.
     */
    public function generateAgentResult(
        string $message,
        array $history = [],
        string $preferredLang = 'auto',
        string $sessionId = 'default_session',
        int $maxNewTokens = 256,
        float $temperature = 0.7,
        ?string $rawMessage = null
    ): array {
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
        $configuredTimeout = ctype_digit($rawTimeout) && (int) $rawTimeout > 0
            ? (int) $rawTimeout
            : self::DEFAULT_TIMEOUT_SECONDS;
        $timeout = min($configuredTimeout, self::DEFAULT_TIMEOUT_SECONDS);

        $baseHeaders = [
            'Accept: application/json',
            'Bypass-Tunnel-Reminder: true',
        ];
        if ($apiKey !== '') {
            $baseHeaders[] = 'X-API-Key: ' . $apiKey;
        }

        $normalizedHistory = [];
        foreach ($history as $item) {
            if (!is_array($item)) {
                continue;
            }
            $role = isset($item['role']) && is_string($item['role']) ? trim($item['role']) : '';
            $content = isset($item['content']) && is_string($item['content']) ? trim($item['content']) : '';
            if ($role !== '' && $content !== '') {
                $normalizedHistory[] = ['role' => $role, 'content' => $content];
            }
        }

        $groundedText = trim($message) !== ''
            ? trim($message)
            : trim((string) ($rawMessage ?? ''));
        $resolvedLang = ($preferredLang !== '' && $preferredLang !== 'auto')
            ? $preferredLang
            : 'en-IN';
        $resolvedSession = $sessionId !== '' ? $sessionId : 'default_session';
        $preferred = self::$preferredEndpoint[$baseUrl] ?? null;

        $result = ['statusCode' => 404, 'body' => ''];
        if ($preferred === null || $preferred === 'generate') {
            try {
                $jsonPayload = json_encode([
                    'prompt' => $message,
                    'history' => $normalizedHistory,
                    'max_new_tokens' => $maxNewTokens,
                    'temperature' => $temperature,
                ], JSON_UNESCAPED_UNICODE | JSON_THROW_ON_ERROR);
            } catch (JsonException) {
                throw new HttpException('Failed to encode AI request payload.', 400);
            }

            $result = $this->executePost(
                $baseUrl . '/generate',
                $jsonPayload,
                array_merge($baseHeaders, ['Content-Type: application/json']),
                $timeout
            );
            if ($result['statusCode'] !== 404) {
                self::$preferredEndpoint[$baseUrl] = 'generate';
            }
        }

        // Fallback 1: Kaggle FastAPI notebooks exposing /api/agent/process.
        if ($result['statusCode'] === 404 && ($preferred === null || $preferred === 'agent_process')) {
            try {
                $agentJsonPayload = json_encode([
                    'text' => $groundedText,
                    'message' => $groundedText,
                    'prompt' => $groundedText,
                    'language' => $resolvedLang,
                    'context' => [
                        'company_id' => 'default_company',
                        'session_id' => $resolvedSession,
                        'history' => $normalizedHistory,
                    ],
                    'company_id' => 'default_company',
                    'session_id' => $resolvedSession,
                    'preferred_lang' => $resolvedLang,
                    'history' => $normalizedHistory,
                    'max_new_tokens' => $maxNewTokens,
                    'temperature' => $temperature,
                ], JSON_UNESCAPED_UNICODE | JSON_THROW_ON_ERROR);
            } catch (JsonException) {
                throw new HttpException('Failed to encode AI agent request payload.', 400);
            }

            $result = $this->executePost(
                $baseUrl . '/api/agent/process',
                $agentJsonPayload,
                array_merge($baseHeaders, ['Content-Type: application/json']),
                $timeout
            );

            // Fallback for older FastAPI notebooks expecting Form(...) multipart fields instead of JSON.
            if ($result['statusCode'] === 422 || $result['statusCode'] === 415) {
                $result = $this->executePost(
                    $baseUrl . '/api/agent/process',
                    [
                        'text' => $groundedText,
                        'message' => $groundedText,
                        'company_id' => 'default_company',
                        'session_id' => $resolvedSession,
                        'preferred_lang' => $resolvedLang,
                    ],
                    $baseHeaders,
                    $timeout
                );
            }
            if ($result['statusCode'] !== 404) {
                self::$preferredEndpoint[$baseUrl] = 'agent_process';
            }
        }

        // Fallback 2: Kaggle Qwen/Qwen3 FastAPI notebooks exposing POST /chat (ChatRequest -> ChatResponse).
        if ($result['statusCode'] === 404 && ($preferred === null || $preferred === 'chat')) {
            $langRule = match ($resolvedLang) {
                'ta-IN' => 'Reply naturally in Tamil.',
                'ml-IN' => 'Reply naturally in Malayalam.',
                'te-IN' => 'Reply naturally in Telugu.',
                'hi-IN' => 'Reply naturally in Hindi.',
                'tanglish' => 'Reply naturally in Tanglish.',
                default => 'Always reply strictly in clear English.',
            };
            $systemPrompt = 'You are NEO AI, a helpful voice & chat assistant. ' . $langRule
                . ' Respond in valid JSON matching: {"spoken_reply":"...","detected_lang":"' . $resolvedLang
                . '","intent":"chat","ui_action":null,"requires_approval":false}';

            try {
                $chatJsonPayload = json_encode([
                    'message' => $groundedText,
                    'system_prompt' => $systemPrompt,
                    'history' => $normalizedHistory,
                    'max_new_tokens' => $maxNewTokens,
                    'temperature' => $temperature,
                ], JSON_UNESCAPED_UNICODE | JSON_THROW_ON_ERROR);
            } catch (JsonException) {
                throw new HttpException('Failed to encode AI chat request payload.', 400);
            }

            $result = $this->executePost(
                $baseUrl . '/chat',
                $chatJsonPayload,
                array_merge($baseHeaders, ['Content-Type: application/json']),
                $timeout
            );
            if ($result['statusCode'] !== 404) {
                self::$preferredEndpoint[$baseUrl] = 'chat';
            }
        }

        return $this->parseResponse($result['statusCode'], $result['body'], $resolvedLang);
    }

    /**
     * @param string|array<string, string> $postFields
     * @param array<int, string> $headers
     * @return array{statusCode: int, body: string}
     */
    private function executePost(
        string $endpoint,
        string|array $postFields,
        array $headers,
        int $timeout
    ): array {
        if (function_exists('set_time_limit')) {
            @set_time_limit($timeout + 25);
        }

        $ch = curl_init($endpoint);
        if ($ch === false) {
            throw new HttpException('Unable to initialize HTTP client for AI service.', 500);
        }

        curl_setopt_array($ch, [
            CURLOPT_POST => true,
            CURLOPT_HTTP_VERSION => CURL_HTTP_VERSION_1_1,
            CURLOPT_POSTFIELDS => $postFields,
            CURLOPT_HTTPHEADER => $headers,
            CURLOPT_RETURNTRANSFER => true,
            CURLOPT_CONNECTTIMEOUT => self::CONNECT_TIMEOUT_SECONDS,
            CURLOPT_TIMEOUT => $timeout,
        ]);
        CaBundle::applyCurlSslOptions($ch);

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

        return [
            'statusCode' => $statusCode,
            'body' => (string) $rawResponse,
        ];
    }

    /**
     * @return array{
     *   reply: string,
     *   detected_lang: string,
     *   remote_action: mixed,
     *   requires_approval: bool,
     *   audio_base64: ?string
     * }
     */
    private function parseResponse(int $statusCode, string $rawResponse, string $fallbackLang = 'en-IN'): array
    {
        if ($statusCode === 401 || $statusCode === 403) {
            throw new HttpException(
                'AI service rejected authentication (invalid AI_SERVICE_API_KEY). Check NEO_API_KEY in Kaggle and AI_SERVICE_API_KEY in backend/.env.',
                502
            );
        }

        if ($statusCode === 502 || $statusCode === 503 || $statusCode === 504 || $statusCode === 530) {
            throw new HttpException(
                "Kaggle inference tunnel is offline or unavailable (HTTP {$statusCode}).",
                503
            );
        }

        try {
            $decoded = json_decode($rawResponse, true, 512, JSON_THROW_ON_ERROR);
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
            $remoteDetail = 'AI service returned an error';
            if (isset($decoded['detail'])) {
                if (is_string($decoded['detail']) && trim($decoded['detail']) !== '') {
                    $remoteDetail = trim($decoded['detail']);
                } elseif (is_array($decoded['detail']) && $decoded['detail'] !== []) {
                    $first = $decoded['detail'][0] ?? null;
                    if (is_array($first) && isset($first['msg']) && is_string($first['msg'])) {
                        $loc = isset($first['loc']) && is_array($first['loc']) ? implode('.', $first['loc']) . ': ' : '';
                        $remoteDetail = $loc . $first['msg'];
                    }
                }
            }
            throw new HttpException(
                "AI service error (HTTP {$statusCode}): {$remoteDetail}",
                502
            );
        }

        // Unwrap Kaggle ChatResponse (`{"raw_reply": "...", "parsed": {...}}`) into a flat candidate map.
        $payload = $decoded;
        if (array_key_exists('raw_reply', $decoded) || array_key_exists('parsed', $decoded)) {
            if (isset($decoded['parsed']) && is_array($decoded['parsed'])) {
                $payload = $decoded['parsed'];
            } else {
                $payload = [];
            }

            if (empty($payload['spoken_reply']) && isset($decoded['raw_reply']) && is_string($decoded['raw_reply'])) {
                $rawText = preg_replace('/<think>[\s\S]*?<\/think>/i', '', $decoded['raw_reply']) ?? $decoded['raw_reply'];
                $rawText = preg_replace('/^```(?:json)?\s*|\s*```$/i', '', trim($rawText)) ?? trim($rawText);
                if (str_starts_with($rawText, '{')) {
                    try {
                        $inner = json_decode($rawText, true, 512, JSON_THROW_ON_ERROR);
                        if (is_array($inner)) {
                            $payload = array_merge($payload, $inner);
                        }
                    } catch (JsonException) {
                    }
                }
                if (empty($payload['spoken_reply']) && $rawText !== '') {
                    $payload['reply'] = $rawText;
                }
            }
        }

        $replyText = null;
        foreach (['spoken_reply', 'reply', 'assistant_reply', 'response', 'answer', 'output', 'text', 'message', 'raw_reply'] as $key) {
            $sourceMap = array_key_exists($key, $payload) ? $payload : $decoded;
            if (isset($sourceMap[$key]) && is_string($sourceMap[$key]) && trim($sourceMap[$key]) !== '') {
                $candidate = preg_replace('/<think>[\s\S]*?<\/think>/i', '', $sourceMap[$key]) ?? $sourceMap[$key];
                $candidate = preg_replace('/<think>[\s\S]*$/i', '', $candidate) ?? $candidate;
                $candidate = preg_replace('/^```(?:json)?\s*|\s*```$/i', '', trim($candidate)) ?? trim($candidate);
                $candidate = preg_replace('/^\s*"?spoken_reply"?\s*:\s*/i', '', $candidate) ?? $candidate;
                $candidate = trim($candidate);
                if ($candidate !== '' && $candidate !== '...') {
                    $replyText = $candidate;
                    break;
                }
            }
        }

        if ($replyText === null) {
            throw new HttpException('AI service returned an empty reply.', 502);
        }

        return [
            'reply' => $replyText,
            'detected_lang' => isset($payload['detected_lang']) && is_string($payload['detected_lang']) && $payload['detected_lang'] !== ''
                ? $payload['detected_lang']
                : ($fallbackLang !== '' ? $fallbackLang : 'en-IN'),
            'remote_action' => $payload['ui_action'] ?? ($decoded['ui_action'] ?? null),
            'requires_approval' => !empty($payload['requires_approval'] ?? ($decoded['requires_approval'] ?? false)),
            'audio_base64' => isset($decoded['audio_base64']) && is_string($decoded['audio_base64']) && $decoded['audio_base64'] !== ''
                ? $decoded['audio_base64']
                : null,
        ];
    }
}
