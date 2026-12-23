<?php

declare(strict_types=1);

namespace NeoAi\Services;

use JsonException;
use NeoAi\Config\CaBundle;
use NeoAi\Config\Env;
use NeoAi\Core\HttpException;

/**
 * HTTP client communicating with the remote FastAPI AI inference service.
 * Supports `/chat`, `/api/agent/process`, and `/generate` endpoints.
 */
final class AiService
{
    private const DEFAULT_TIMEOUT_SECONDS = 45;
    private const MAX_TIMEOUT_SECONDS = 90;
    private const STREAM_TIMEOUT_SECONDS = 150;
    private const CONNECT_TIMEOUT_SECONDS = 6;
    private const MAX_HISTORY_ITEMS = 4;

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
        float $temperature = 0.5
    ): string {
        $result = $this->generateAgentResult(
            $message,
            $history,
            'auto',
            'default_session',
            $maxNewTokens,
            $temperature
        );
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
        float $temperature = 0.5,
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
        $timeout = min(max($configuredTimeout, 75), self::MAX_TIMEOUT_SECONDS);

        $baseHeaders = [
            'Accept: application/json',
            'Bypass-Tunnel-Reminder: true',
        ];
        if ($apiKey !== '') {
            $baseHeaders[] = 'X-API-Key: ' . $apiKey;
        }

        $normalizedHistory = $this->normalizeHistory($history);

        $groundedText = trim($message) !== ''
            ? trim($message)
            : trim((string) ($rawMessage ?? ''));

        if ($groundedText === '') {
            throw new HttpException('Message cannot be empty.', 400);
        }

        $resolvedLang = ($preferredLang !== '' && $preferredLang !== 'auto')
            ? $preferredLang
            : 'en-IN';
        $resolvedSession = trim($sessionId) !== '' ? trim($sessionId) : 'default_session';

        $preferred = self::$preferredEndpoint[$baseUrl] ?? $this->readCachedEndpoint($baseUrl);
        if ($preferred === null) {
            $detected = $this->detectEndpointFromOpenApi($baseUrl, $baseHeaders);
            if ($detected !== null) {
                $preferred = $detected;
                $this->writeCachedEndpoint($baseUrl, $detected);
            }
        }

        $result = ['statusCode' => 404, 'body' => ''];
        $modesToTry = $preferred !== null
            ? array_values(array_unique([$preferred, 'chat', 'agent_process', 'generate']))
            : ['chat', 'agent_process', 'generate'];

        foreach ($modesToTry as $mode) {
            $result = match ($mode) {
                'chat' => $this->postChatEndpoint(
                    $baseUrl,
                    $baseHeaders,
                    $groundedText,
                    $resolvedLang,
                    $normalizedHistory,
                    $maxNewTokens,
                    $temperature,
                    $timeout
                ),
                'agent_process' => $this->postAgentProcessEndpoint(
                    $baseUrl,
                    $baseHeaders,
                    $groundedText,
                    $resolvedLang,
                    $resolvedSession,
                    $normalizedHistory,
                    $maxNewTokens,
                    $temperature,
                    $timeout
                ),
                default => $this->postGenerateEndpoint(
                    $baseUrl,
                    $baseHeaders,
                    $groundedText,
                    $normalizedHistory,
                    $maxNewTokens,
                    $temperature,
                    $timeout
                ),
            };

            if ($result['statusCode'] !== 404) {
                $this->writeCachedEndpoint($baseUrl, $mode);
                break;
            }
        }

        return $this->parseResponse($result['statusCode'], $result['body'], $resolvedLang);
    }

    /**
     * Keeps only the latest valid user/assistant turns without system injections or DB metadata noise.
     *
     * @param array<int, mixed> $history
     * @return array<int, array{role: string, content: string}>
     */
    private function normalizeHistory(array $history): array
    {
        $clean = [];
        foreach ($history as $item) {
            if (!is_array($item)) {
                continue;
            }
            $role = isset($item['role']) && is_string($item['role']) ? strtolower(trim($item['role'])) : '';
            $content = isset($item['content']) && is_string($item['content']) ? trim($item['content']) : '';
            if (!in_array($role, ['user', 'assistant'], true) || $content === '') {
                continue;
            }
            // Skip leaked profile/account dump lines if present in older chat history.
            if (preg_match('/\b(authenticated user|active account|communication messages|discussions while sending)\b/i', $content)) {
                continue;
            }
            $truncatedContent = function_exists('mb_substr')
                ? mb_substr($content, 0, 800, 'UTF-8')
                : substr($content, 0, 800);
            $clean[] = [
                'role' => $role,
                'content' => $truncatedContent,
            ];
        }

        if (count($clean) > self::MAX_HISTORY_ITEMS) {
            return array_slice($clean, -self::MAX_HISTORY_ITEMS);
        }

        return $clean;
    }

    /**
     * @param array<int, string> $baseHeaders
     * @param array<int, array{role: string, content: string}> $history
     * @return array{statusCode: int, body: string}
     */
    private function postGenerateEndpoint(
        string $baseUrl,
        array $baseHeaders,
        string $message,
        array $history,
        int $maxNewTokens,
        float $temperature,
        int $timeout
    ): array {
        try {
            $jsonPayload = json_encode([
                'prompt' => $message,
                'history' => $history,
                'max_new_tokens' => $maxNewTokens,
                'temperature' => $temperature,
            ], JSON_UNESCAPED_UNICODE | JSON_THROW_ON_ERROR);
        } catch (JsonException) {
            throw new HttpException('Failed to encode AI request payload.', 400);
        }

        return $this->executePost(
            $baseUrl . '/generate',
            $jsonPayload,
            array_merge($baseHeaders, ['Content-Type: application/json']),
            $timeout
        );
    }

    /**
     * @param array<int, string> $baseHeaders
     * @param array<int, array{role: string, content: string}> $history
     * @return array{statusCode: int, body: string}
     */
    private function postAgentProcessEndpoint(
        string $baseUrl,
        array $baseHeaders,
        string $groundedText,
        string $resolvedLang,
        string $resolvedSession,
        array $history,
        int $maxNewTokens,
        float $temperature,
        int $timeout
    ): array {
        try {
            $agentJsonPayload = json_encode([
                'text' => $groundedText,
                'message' => $groundedText,
                'prompt' => $groundedText,
                'language' => $resolvedLang,
                'context' => [
                    'company_id' => 'default_company',
                    'session_id' => $resolvedSession,
                    'history' => $history,
                ],
                'company_id' => 'default_company',
                'session_id' => $resolvedSession,
                'preferred_lang' => $resolvedLang,
                'history' => $history,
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

        return $result;
    }

    public function buildSystemPrompt(string $resolvedLang): string
    {
        $langRule = match ($resolvedLang) {
            'ta-IN' => 'Reply naturally in Tamil.',
            'ml-IN' => 'Reply naturally in Malayalam.',
            'te-IN' => 'Reply naturally in Telugu.',
            'hi-IN' => 'Reply naturally in Hindi.',
            'tanglish' => 'Reply naturally in Tanglish.',
            default => 'Reply only in clear, natural English unless the user explicitly writes in Tamil, Tanglish, Hindi, Telugu, or Malayalam.',
        };

        return 'You are NEO AI, a helpful, concise assistant like Gemini. '
            . $langRule
            . ' Format structured answers cleanly using Markdown headings, bullet lists, tables, and fenced code blocks when helpful. '
            . 'Answer directly from the first line without repeating phrases, inventing unsupported languages, or dumping account/database stats unless asked.';
    }

    /**
     * Streams tokens from `<AI_SERVICE_URL>/chat/stream` (SSE) and invokes `$onToken` as text arrives.
     * Returns status metadata without printing if the upstream endpoint fails before emitting tokens,
     * allowing the controller to fall back seamlessly to `/chat`.
     *
     * @param array<int, array{role: string, content: string}> $history
     * @param callable(string): void                           $onToken
     * @return array{ok: bool, statusCode: int, reply: string, error: ?string}
     */
    public function streamChat(
        string $message,
        array $history = [],
        string $preferredLang = 'en-IN',
        int $maxNewTokens = 320,
        float $temperature = 0.5,
        ?callable $onToken = null
    ): array {
        $baseUrl = rtrim(trim(Env::get('AI_SERVICE_URL', '')), '/');
        if ($baseUrl === '' || filter_var($baseUrl, FILTER_VALIDATE_URL) === false) {
            return [
                'ok' => false,
                'statusCode' => 503,
                'reply' => '',
                'error' => 'AI service URL is not configured. Set AI_SERVICE_URL in backend/.env.',
            ];
        }

        if (!function_exists('curl_init')) {
            return [
                'ok' => false,
                'statusCode' => 500,
                'reply' => '',
                'error' => 'PHP curl extension is required for AI service calls.',
            ];
        }

        $cleanMessage = trim($message);
        if ($cleanMessage === '') {
            return [
                'ok' => false,
                'statusCode' => 400,
                'reply' => '',
                'error' => 'Message cannot be empty.',
            ];
        }

        $resolvedLang = ($preferredLang !== '' && $preferredLang !== 'auto') ? $preferredLang : 'en-IN';
        $normalizedHistory = $this->normalizeHistory($history);
        $apiKey = trim(Env::get('AI_SERVICE_API_KEY', ''));

        $headers = [
            'Accept: text/event-stream',
            'Content-Type: application/json',
            'Bypass-Tunnel-Reminder: true',
        ];
        if ($apiKey !== '') {
            $headers[] = 'X-API-Key: ' . $apiKey;
        }

        try {
            $payload = json_encode([
                'message' => $cleanMessage,
                'prompt' => $cleanMessage,
                'system_prompt' => $this->buildSystemPrompt($resolvedLang),
                'history' => $normalizedHistory,
                'max_new_tokens' => $maxNewTokens,
                'temperature' => $temperature,
                'stream' => true,
            ], JSON_UNESCAPED_UNICODE | JSON_THROW_ON_ERROR);
        } catch (JsonException) {
            return [
                'ok' => false,
                'statusCode' => 400,
                'reply' => '',
                'error' => 'Failed to encode AI stream request payload.',
            ];
        }

        $timeout = self::STREAM_TIMEOUT_SECONDS;
        if (function_exists('set_time_limit')) {
            @set_time_limit($timeout + 30);
        }

        $ch = curl_init($baseUrl . '/chat/stream');
        if ($ch === false) {
            return [
                'ok' => false,
                'statusCode' => 500,
                'reply' => '',
                'error' => 'Unable to initialize HTTP client for AI streaming.',
            ];
        }

        $upstreamStatus = 0;
        $lineBuffer = '';
        $errorBody = '';
        $accumulated = '';
        $emittedAny = false;
        $insideThink = false;

        $extractDelta = static function (string $data): array {
            $trimmed = trim($data);
            if ($trimmed === '' || $trimmed === '[DONE]') {
                return ['done' => $trimmed === '[DONE]', 'delta' => '', 'error' => null];
            }
            if (str_starts_with($trimmed, '{')) {
                try {
                    $decoded = json_decode($trimmed, true, 64, JSON_THROW_ON_ERROR);
                    if (is_array($decoded)) {
                        if (isset($decoded['error']) && is_string($decoded['error']) && trim($decoded['error']) !== '') {
                            return ['done' => true, 'delta' => '', 'error' => trim($decoded['error'])];
                        }
                        if (!empty($decoded['done'])) {
                            $tail = '';
                            foreach (['token', 'delta', 'chunk', 'text', 'content'] as $k) {
                                if (isset($decoded[$k]) && is_string($decoded[$k])) {
                                    $tail = $decoded[$k];
                                    break;
                                }
                            }
                            return ['done' => true, 'delta' => $tail, 'error' => null];
                        }
                        foreach (['delta', 'token', 'chunk', 'text', 'content', 'reply', 'response'] as $k) {
                            if (isset($decoded[$k]) && is_string($decoded[$k]) && $decoded[$k] !== '') {
                                return ['done' => false, 'delta' => $decoded[$k], 'error' => null];
                            }
                        }
                        return ['done' => false, 'delta' => '', 'error' => null];
                    }
                } catch (JsonException) {
                }
            }
            return ['done' => false, 'delta' => $data, 'error' => null];
        };

        $streamError = null;
        curl_setopt_array($ch, [
            CURLOPT_POST => true,
            CURLOPT_HTTP_VERSION => CURL_HTTP_VERSION_1_1,
            CURLOPT_POSTFIELDS => $payload,
            CURLOPT_HTTPHEADER => $headers,
            CURLOPT_RETURNTRANSFER => false,
            CURLOPT_CONNECTTIMEOUT => self::CONNECT_TIMEOUT_SECONDS,
            CURLOPT_TIMEOUT => $timeout,
            CURLOPT_HEADERFUNCTION => static function ($curl, string $headerLine) use (&$upstreamStatus): int {
                if (preg_match('/^HTTP\/\S+\s+(\d{3})/', trim($headerLine), $m) === 1) {
                    $upstreamStatus = (int) $m[1];
                }
                return strlen($headerLine);
            },
            CURLOPT_WRITEFUNCTION => static function ($curl, string $chunk) use (
                &$upstreamStatus,
                &$lineBuffer,
                &$errorBody,
                &$accumulated,
                &$emittedAny,
                &$insideThink,
                &$streamError,
                $extractDelta,
                $onToken
            ): int {
                $len = strlen($chunk);
                if ($upstreamStatus >= 400 || $upstreamStatus === 0) {
                    $errorBody .= $chunk;
                    return $len;
                }

                $lineBuffer .= $chunk;
                while (($nlPos = strpos($lineBuffer, "\n")) !== false) {
                    $line = rtrim(substr($lineBuffer, 0, $nlPos), "\r");
                    $lineBuffer = substr($lineBuffer, $nlPos + 1);

                    if ($line === '' || str_starts_with($line, ':') || str_starts_with($line, 'event:')) {
                        continue;
                    }
                    if (str_starts_with($line, 'data:')) {
                        $data = ltrim(substr($line, 5));
                        $parsed = $extractDelta($data);
                        if ($parsed['error'] !== null) {
                            $streamError = $parsed['error'];
                            continue;
                        }
                        $delta = $parsed['delta'];
                        if ($delta !== '') {
                            if (str_contains($delta, '<think>')) {
                                $insideThink = true;
                                $before = strstr($delta, '<think>', true);
                                $delta = $before !== false ? $before : '';
                            }
                            if ($insideThink) {
                                if (str_contains($parsed['delta'], '</think>')) {
                                    $after = substr(strstr($parsed['delta'], '</think>') ?: '', strlen('</think>'));
                                    $insideThink = false;
                                    $delta = ($delta !== '' ? $delta : '') . $after;
                                } else {
                                    if ($delta !== '') {
                                        $accumulated .= $delta;
                                        $emittedAny = true;
                                        if ($onToken !== null) {
                                            $onToken($delta);
                                        }
                                    }
                                    continue;
                                }
                            }
                            if ($delta !== '') {
                                $accumulated .= $delta;
                                $emittedAny = true;
                                if ($onToken !== null) {
                                    $onToken($delta);
                                }
                            }
                        }
                    }
                }
                return $len;
            },
        ]);
        CaBundle::applyCurlSslOptions($ch);

        $ok = curl_exec($ch);
        $curlErrno = curl_errno($ch);
        $curlError = curl_error($ch);
        if ($upstreamStatus === 0) {
            $upstreamStatus = (int) curl_getinfo($ch, CURLINFO_HTTP_CODE);
        }
        curl_close($ch);

        // Flush any remaining partial line without newline
        if ($upstreamStatus === 200 && trim($lineBuffer) !== '') {
            $tailLine = trim($lineBuffer);
            if (str_starts_with($tailLine, 'data:')) {
                $parsed = $extractDelta(ltrim(substr($tailLine, 5)));
                if ($parsed['delta'] !== '' && !$insideThink) {
                    $accumulated .= $parsed['delta'];
                    $emittedAny = true;
                    if ($onToken !== null) {
                        $onToken($parsed['delta']);
                    }
                }
            }
        }

        if ($ok === false || $curlErrno !== 0) {
            if ($emittedAny) {
                return [
                    'ok' => true,
                    'statusCode' => 200,
                    'reply' => $accumulated,
                    'error' => null,
                ];
            }
            return [
                'ok' => false,
                'statusCode' => $curlErrno === CURLE_OPERATION_TIMEDOUT ? 504 : 503,
                'reply' => '',
                'error' => $curlErrno === CURLE_OPERATION_TIMEDOUT
                    ? 'AI streaming service timed out waiting for a response.'
                    : 'AI inference tunnel is unreachable (' . ($curlError !== '' ? $curlError : 'Connection failed') . ').',
            ];
        }

        if ($upstreamStatus !== 200 || $streamError !== null) {
            return [
                'ok' => false,
                'statusCode' => $upstreamStatus > 0 ? $upstreamStatus : 502,
                'reply' => $accumulated,
                'error' => $streamError ?? ($errorBody !== '' ? $errorBody : "Upstream HTTP {$upstreamStatus}"),
            ];
        }

        if (!$emittedAny && trim($accumulated) === '') {
            return [
                'ok' => false,
                'statusCode' => 502,
                'reply' => '',
                'error' => 'AI stream ended without content.',
            ];
        }

        return [
            'ok' => true,
            'statusCode' => 200,
            'reply' => $accumulated,
            'error' => null,
        ];
    }

    /**
     * Forwards an uploaded file + prompt (`multipart/form-data`) to `<AI_SERVICE_URL>/chat/file`.
     *
     * @param array<int, array{role: string, content: string}> $history
     * @return array{
     *   statusCode: int,
     *   result: ?array{
     *     reply: string,
     *     detected_lang: string,
     *     remote_action: mixed,
     *     requires_approval: bool,
     *     audio_base64: ?string
     *   }
     * }
     * @throws HttpException When tunnel/network errors occur.
     */
    public function sendFileToChatEndpoint(
        string $tmpFilePath,
        string $originalFilename,
        string $mimeType,
        string $message,
        array $history = [],
        string $preferredLang = 'en-IN',
        int $maxNewTokens = 360,
        float $temperature = 0.45
    ): array {
        $baseUrl = rtrim(trim(Env::get('AI_SERVICE_URL', '')), '/');
        if ($baseUrl === '' || filter_var($baseUrl, FILTER_VALIDATE_URL) === false) {
            throw new HttpException(
                'AI service URL is not configured. Set AI_SERVICE_URL in backend/.env.',
                503
            );
        }

        if (!function_exists('curl_init') || !class_exists(\CURLFile::class)) {
            throw new HttpException('PHP curl extension with CURLFile is required for file uploads.', 500);
        }

        $timeout = self::STREAM_TIMEOUT_SECONDS;
        if (function_exists('set_time_limit')) {
            @set_time_limit($timeout + 30);
        }

        $resolvedLang = ($preferredLang !== '' && $preferredLang !== 'auto') ? $preferredLang : 'en-IN';
        $apiKey = trim(Env::get('AI_SERVICE_API_KEY', ''));
        $headers = [
            'Accept: application/json',
            'Bypass-Tunnel-Reminder: true',
        ];
        if ($apiKey !== '') {
            $headers[] = 'X-API-Key: ' . $apiKey;
        }

        $historyJson = '[]';
        try {
            $historyJson = json_encode($this->normalizeHistory($history), JSON_UNESCAPED_UNICODE | JSON_THROW_ON_ERROR);
        } catch (JsonException) {
        }

        $postFields = [
            'file' => new \CURLFile($tmpFilePath, $mimeType !== '' ? $mimeType : 'application/octet-stream', $originalFilename),
            'message' => trim($message) !== '' ? trim($message) : "Analyze this file ({$originalFilename}).",
            'system_prompt' => $this->buildSystemPrompt($resolvedLang),
            'history' => $historyJson,
            'max_new_tokens' => (string) $maxNewTokens,
            'temperature' => (string) $temperature,
        ];

        $ch = curl_init($baseUrl . '/chat/file');
        if ($ch === false) {
            throw new HttpException('Unable to initialize HTTP client for file upload.', 500);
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
                throw new HttpException('AI file processing timed out waiting for a response.', 504);
            }
            $detail = $curlError !== '' ? $curlError : 'Connection failed';
            throw new HttpException("AI inference tunnel is unreachable ({$detail}).", 503);
        }

        if ($statusCode === 404 || $statusCode === 405) {
            return ['statusCode' => $statusCode, 'result' => null];
        }

        return [
            'statusCode' => $statusCode,
            'result' => $this->parseResponse($statusCode, (string) $rawResponse, $resolvedLang),
        ];
    }

    /**
     * @param array<int, string> $baseHeaders
     * @param array<int, array{role: string, content: string}> $history
     * @return array{statusCode: int, body: string}
     */
    private function postChatEndpoint(
        string $baseUrl,
        array $baseHeaders,
        string $groundedText,
        string $resolvedLang,
        array $history,
        int $maxNewTokens,
        float $temperature,
        int $timeout
    ): array {
        $systemPrompt = $this->buildSystemPrompt($resolvedLang);

        try {
            $chatJsonPayload = json_encode([
                'message' => $groundedText,
                'system_prompt' => $systemPrompt,
                'history' => $history,
                'max_new_tokens' => $maxNewTokens,
                'temperature' => $temperature,
            ], JSON_UNESCAPED_UNICODE | JSON_THROW_ON_ERROR);
        } catch (JsonException) {
            throw new HttpException('Failed to encode AI chat request payload.', 400);
        }

        return $this->executePost(
            $baseUrl . '/chat',
            $chatJsonPayload,
            array_merge($baseHeaders, ['Content-Type: application/json']),
            $timeout
        );
    }

    private function endpointCachePath(): string
    {
        return dirname(__DIR__, 2) . DIRECTORY_SEPARATOR . 'storage' . DIRECTORY_SEPARATOR . 'cache' . DIRECTORY_SEPARATOR . 'ai_endpoints.json';
    }

    private function readCachedEndpoint(string $baseUrl): ?string
    {
        $path = $this->endpointCachePath();
        if (!is_file($path) || !is_readable($path)) {
            return null;
        }
        $raw = @file_get_contents($path);
        if (!is_string($raw) || trim($raw) === '') {
            return null;
        }
        try {
            $map = json_decode($raw, true, 16, JSON_THROW_ON_ERROR);
            if (is_array($map) && isset($map[$baseUrl]) && is_string($map[$baseUrl])) {
                self::$preferredEndpoint[$baseUrl] = $map[$baseUrl];
                return $map[$baseUrl];
            }
        } catch (JsonException) {
        }
        return null;
    }

    private function writeCachedEndpoint(string $baseUrl, string $mode): void
    {
        self::$preferredEndpoint[$baseUrl] = $mode;
        $path = $this->endpointCachePath();
        $dir = dirname($path);
        if (!is_dir($dir)) {
            @mkdir($dir, 0775, true);
        }
        $map = [];
        if (is_file($path) && is_readable($path)) {
            $raw = @file_get_contents($path);
            if (is_string($raw)) {
                try {
                    $decoded = json_decode($raw, true, 16, JSON_THROW_ON_ERROR);
                    if (is_array($decoded)) {
                        $map = $decoded;
                    }
                } catch (JsonException) {
                }
            }
        }
        $map[$baseUrl] = $mode;
        try {
            @file_put_contents($path, json_encode($map, JSON_PRETTY_PRINT | JSON_UNESCAPED_SLASHES | JSON_THROW_ON_ERROR));
        } catch (JsonException) {
        }
    }

    /**
     * @param array<int, string> $baseHeaders
     */
    private function detectEndpointFromOpenApi(string $baseUrl, array $baseHeaders): ?string
    {
        $ch = curl_init($baseUrl . '/openapi.json');
        if ($ch === false) {
            return null;
        }
        curl_setopt_array($ch, [
            CURLOPT_RETURNTRANSFER => true,
            CURLOPT_HTTP_VERSION => CURL_HTTP_VERSION_1_1,
            CURLOPT_HTTPHEADER => $baseHeaders,
            CURLOPT_CONNECTTIMEOUT => 3,
            CURLOPT_TIMEOUT => 4,
        ]);
        CaBundle::applyCurlSslOptions($ch);
        $raw = curl_exec($ch);
        $code = (int) curl_getinfo($ch, CURLINFO_HTTP_CODE);
        curl_close($ch);

        if ($code !== 200 || !is_string($raw)) {
            return null;
        }
        try {
            $spec = json_decode($raw, true, 32, JSON_THROW_ON_ERROR);
            $paths = is_array($spec['paths'] ?? null) ? $spec['paths'] : [];
            if (isset($paths['/chat'])) {
                return 'chat';
            }
            if (isset($paths['/api/agent/process'])) {
                return 'agent_process';
            }
            if (isset($paths['/generate'])) {
                return 'generate';
            }
        } catch (JsonException) {
        }
        return null;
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
                'AI service rejected authentication (invalid AI_SERVICE_API_KEY). Check NEO_API_KEY in server and AI_SERVICE_API_KEY in backend/.env.',
                502
            );
        }

        if ($statusCode === 502 || $statusCode === 503 || $statusCode === 504 || $statusCode === 530) {
            throw new HttpException(
                "AI inference tunnel is offline or unavailable (HTTP {$statusCode}).",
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

        $payload = $decoded;
        if (array_key_exists('raw_reply', $decoded) || array_key_exists('parsed', $decoded)) {
            $payload = isset($decoded['parsed']) && is_array($decoded['parsed']) ? $decoded['parsed'] : [];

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
                $candidate = trim($candidate, " \t\n\r\0\x0B\"");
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