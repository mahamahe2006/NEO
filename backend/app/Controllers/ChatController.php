<?php

declare(strict_types=1);

namespace NeoAi\Controllers;

use NeoAi\Config\Database;
use NeoAi\Core\HttpException;
use NeoAi\Core\Request;
use NeoAi\Core\Response;
use NeoAi\Services\AgentAutomationService;
use NeoAi\Services\AiService;
use NeoAi\Services\AssistantService;
use NeoAi\Services\AuthService;
use NeoAi\Services\ConversationService;
use NeoAi\Services\DocumentExtractorService;
use Throwable;

/**
 * Handles live AI chat (Kaggle Qwen3 + LoRA), MySQL conversation persistence,
 * automation intents, and curated Explore topics.
 */
final class ChatController
{
    public function __construct(
        private readonly AiService $aiService = new AiService(),
        private readonly AssistantService $assistantService = new AssistantService(),
        private readonly AuthService $authService = new AuthService(),
        private readonly ConversationService $conversationService = new ConversationService(),
        private readonly AgentAutomationService $automationService = new AgentAutomationService(),
        private readonly DocumentExtractorService $documentExtractor = new DocumentExtractorService()
    ) {
    }

    /**
     * GET /api/topics
     * Returns curated topics for the mobile app Explore / Home view.
     */
    public function getTopics(Request $request): void
    {
        Response::json([
            'topics' => $this->assistantService->getTopics(),
        ], 200);
    }

    /**
     * GET /api/chat/history
     * Returns real persisted user/assistant chat messages from MySQL.
     */
    public function getHistory(Request $request): void
    {
        try {
            $userId = $this->resolveOptionalUserId($request);
            $limit = isset($request->query['limit']) && ctype_digit($request->query['limit'])
                ? (int) $request->query['limit']
                : 30;
            $messages = $this->automationService->fetchRecentMessages($userId, $limit);

            Response::json([
                'success' => true,
                'messages' => $messages,
            ], 200);
        } catch (Throwable $exception) {
            error_log('[Chat History Error] ' . $exception->getMessage());
            Response::json([
                'success' => false,
                'error' => 'Unable to load chat history.',
            ], 500);
        }
    }

    /**
     * POST /api/chat
     * Expects: { "message": "...", "history": [{"role": "user"|"assistant", "content": "..."}] }
     */
    public function sendMessage(Request $request): void
    {
        try {
            $rawMessage = $request->body['message'] ?? '';
            $message = is_string($rawMessage) ? trim($rawMessage) : '';

            if ($message === '') {
                Response::json([
                    'success' => false,
                    'error' => 'Message is required.',
                ], 422);
                return;
            }

            $history = $this->automationService->normalizeHistory($request->body['history'] ?? []);
            $rawLang = $request->body['language'] ?? 'auto';
            $preferredLang = is_string($rawLang) && trim($rawLang) !== '' ? trim($rawLang) : 'auto';
            $userId = $this->resolveOptionalUserId($request);

            $attachmentInfo = $this->documentExtractor->buildAttachmentContext($request->body['attachments'] ?? []);
            $documentContext = $attachmentInfo['context_text'];

            if ($documentContext === '' && $attachmentInfo['unreadable_documents'] !== []) {
                $docNames = implode(', ', $attachmentInfo['unreadable_documents']);
                $noticeReply = "I received {$docNames}, but no selectable text could be extracted from it (it may be a scanned image or password-protected PDF). Please paste the key text or share a searchable PDF/TXT file so I can summarize it accurately.";
                Response::json([
                    'success' => true,
                    'reply' => $noticeReply,
                    'spoken_reply' => $noticeReply,
                    'detected_lang' => 'en-IN',
                    'action' => null,
                    'requires_approval' => false,
                    'audio_base64' => null,
                ], 200);
                return;
            }

            $turn = $this->automationService->processConversationTurn(
                $this->aiService,
                $message,
                $history,
                $preferredLang,
                $userId,
                $documentContext !== '' ? 320 : 180,
                $documentContext !== '' ? 0.45 : 0.5,
                $documentContext
            );
            $reply = (string) $turn['reply'];

            $rawConversationId = $request->body['conversation_id'] ?? null;
            $conversationId = is_int($rawConversationId)
                ? $rawConversationId
                : (is_string($rawConversationId) && ctype_digit($rawConversationId) ? (int) $rawConversationId : null);

            $persistedConversation = null;
            if ($userId !== null) {
                try {
                    $persistedConversation = $this->conversationService->appendExchange(
                        $userId,
                        $conversationId,
                        $message,
                        $reply
                    );
                } catch (Throwable $exception) {
                    if (str_contains($exception->getMessage(), '2006') ||
                        str_contains(strtolower($exception->getMessage()), 'gone away')) {
                        try {
                            Database::reconnect();
                            $persistedConversation = $this->conversationService->appendExchange(
                                $userId,
                                $conversationId,
                                $message,
                                $reply
                            );
                        } catch (Throwable $retryException) {
                            error_log('[Auth Chat Persistence Skipped Retry] ' . $retryException->getMessage());
                        }
                    } else {
                        error_log('[Auth Chat Persistence Skipped] ' . $exception->getMessage());
                    }
                }
            } else {
                $this->automationService->persistConversationExchange(
                    null,
                    $conversationId,
                    $message,
                    $reply
                );
            }

            $payload = [
                'success' => true,
                'reply' => $reply,
                'spoken_reply' => $turn['spoken_reply'],
                'detected_lang' => $turn['detected_lang'],
                'action' => $turn['action'],
                'requires_approval' => $turn['requires_approval'],
                'audio_base64' => $turn['audio_base64'] ?? null,
            ];
            if ($attachmentInfo['extracted_excerpts'] !== []) {
                $payload['extracted_excerpts'] = $attachmentInfo['extracted_excerpts'];
            }
            if ($persistedConversation !== null) {
                $payload['conversation'] = $persistedConversation;
            }

            Response::json($payload, 200);
        } catch (HttpException $exception) {
            Response::json([
                'success' => false,
                'error' => $exception->getMessage(),
            ], $exception->statusCode);
        } catch (Throwable $exception) {
            error_log('[Chat Error] ' . $exception->getMessage());
            Response::json([
                'success' => false,
                'error' => 'Unable to process chat request right now.',
            ], 500);
        }
    }

    /**
     * POST /api/chat/stream
     * SSE proxy forwarding `<AI_SERVICE_URL>/chat/stream` chunks immediately to Flutter.
     * Preserves automation intents, language preferences, MySQL history, and `/chat` fallback.
     */
    public function streamMessage(Request $request): void
    {
        try {
            $rawMessage = $request->body['message'] ?? '';
            $message = is_string($rawMessage) ? trim($rawMessage) : '';
            if ($message === '') {
                Response::json([
                    'success' => false,
                    'error' => 'Message is required.',
                ], 422);
                return;
            }

            $history = $this->automationService->normalizeHistory($request->body['history'] ?? []);
            $rawLang = $request->body['language'] ?? 'auto';
            $preferredLang = is_string($rawLang) && trim($rawLang) !== '' ? trim($rawLang) : 'auto';
            $userId = $this->resolveOptionalUserId($request);

            $rawConversationId = $request->body['conversation_id'] ?? null;
            $conversationId = is_int($rawConversationId)
                ? $rawConversationId
                : (is_string($rawConversationId) && ctype_digit($rawConversationId) ? (int) $rawConversationId : null);

            $prep = $this->automationService->prepareStreamContext(
                $message,
                $history,
                $preferredLang,
                $userId
            );

            $this->beginSseResponse();

            if ($prep['direct_turn'] !== null) {
                $turn = $prep['direct_turn'];
                $this->emitSseJson(['token' => $turn['reply']]);
                $persisted = $this->persistExchangeSafely($userId, $conversationId, $message, $turn['reply']);
                $this->emitSseJson([
                    'done' => true,
                    'reply' => $turn['reply'],
                    'spoken_reply' => $turn['spoken_reply'],
                    'detected_lang' => $turn['detected_lang'],
                    'action' => $turn['action'],
                    'requires_approval' => $turn['requires_approval'],
                    'audio_base64' => $turn['audio_base64'] ?? null,
                    'conversation' => $persisted,
                ]);
                echo "data: [DONE]\n\n";
                @flush();
                return;
            }

            if (!empty($prep['force_non_streaming'])) {
                $turn = $this->automationService->processConversationTurn(
                    $this->aiService,
                    $message,
                    $history,
                    $preferredLang,
                    $userId,
                    220,
                    0.5
                );
                $this->emitSseJson(['token' => $turn['reply']]);
                $persisted = $this->persistExchangeSafely($userId, $conversationId, $message, (string) $turn['reply']);
                $this->emitSseJson([
                    'done' => true,
                    'reply' => $turn['reply'],
                    'spoken_reply' => $turn['spoken_reply'],
                    'detected_lang' => $turn['detected_lang'],
                    'action' => $turn['action'],
                    'requires_approval' => $turn['requires_approval'],
                    'audio_base64' => $turn['audio_base64'] ?? null,
                    'conversation' => $persisted,
                ]);
                echo "data: [DONE]\n\n";
                @flush();
                return;
            }

            $streamResult = $this->aiService->streamChat(
                $prep['prompt_for_model'],
                $prep['clean_history'],
                $prep['effective_lang'],
                320,
                0.5,
                function (string $delta): void {
                    $this->emitSseJson(['token' => $delta]);
                }
            );

            $rawReply = $streamResult['reply'];
            if (!$streamResult['ok'] || trim($rawReply) === '') {
                // If streaming failed before yielding text, fall back to `/chat` (`/api/chat` core pipeline).
                $turn = $this->automationService->processConversationTurn(
                    $this->aiService,
                    $message,
                    $history,
                    $preferredLang,
                    $userId,
                    240,
                    0.5
                );
                $fallbackReply = (string) $turn['reply'];
                $this->emitSseJson(['token' => $fallbackReply]);
                $persisted = $this->persistExchangeSafely($userId, $conversationId, $message, $fallbackReply);
                $this->emitSseJson([
                    'done' => true,
                    'reply' => $fallbackReply,
                    'spoken_reply' => $turn['spoken_reply'],
                    'detected_lang' => $turn['detected_lang'],
                    'action' => $turn['action'],
                    'requires_approval' => $turn['requires_approval'],
                    'audio_base64' => $turn['audio_base64'] ?? null,
                    'conversation' => $persisted,
                ]);
                echo "data: [DONE]\n\n";
                @flush();
                return;
            }

            $displayReply = $this->automationService->toDisplayMarkdown($rawReply);
            $spokenReply = $this->automationService->toSpokenText($rawReply);
            $persisted = $this->persistExchangeSafely($userId, $conversationId, $message, $displayReply);

            $this->emitSseJson([
                'done' => true,
                'reply' => $displayReply,
                'spoken_reply' => $spokenReply,
                'detected_lang' => $prep['effective_lang'],
                'action' => null,
                'requires_approval' => false,
                'audio_base64' => null,
                'conversation' => $persisted,
            ]);
            echo "data: [DONE]\n\n";
            @flush();
        } catch (HttpException $exception) {
            if (!headers_sent()) {
                Response::json([
                    'success' => false,
                    'error' => $exception->getMessage(),
                ], $exception->statusCode);
                return;
            }
            $this->emitSseJson([
                'error' => $exception->getMessage(),
                'status_code' => $exception->statusCode,
            ]);
            echo "data: [DONE]\n\n";
            @flush();
        } catch (Throwable $exception) {
            error_log('[Chat Stream Error] ' . $exception->getMessage());
            if (!headers_sent()) {
                Response::json([
                    'success' => false,
                    'error' => 'Unable to stream chat response right now.',
                ], 500);
                return;
            }
            $this->emitSseJson(['error' => 'Unable to stream chat response right now.']);
            echo "data: [DONE]\n\n";
            @flush();
        }
    }

    /**
     * POST /api/chat/file
     * Multipart upload proxy for `.pdf`, `.txt`, `.md`, `.py`, `.php` + `message` -> `<AI_SERVICE_URL>/chat/file`,
     * with local text-extraction fallback if upstream `/chat/file` returns 404/405.
     */
    public function uploadChatFile(Request $request): void
    {
        try {
            $uploaded = $_FILES['file'] ?? ($_FILES['document'] ?? null);
            if (!is_array($uploaded)) {
                foreach ($_FILES as $candidate) {
                    if (is_array($candidate)) {
                        $uploaded = $candidate;
                        break;
                    }
                }
            }

            if (!is_array($uploaded) || empty($uploaded['tmp_name']) || !is_uploaded_file((string) $uploaded['tmp_name'])) {
                Response::json([
                    'success' => false,
                    'error' => 'Please attach a valid file (.pdf, .txt, .md, .py, .php).',
                ], 422);
                return;
            }

            $uploadErr = (int) ($uploaded['error'] ?? UPLOAD_ERR_NO_FILE);
            if ($uploadErr !== UPLOAD_ERR_OK) {
                Response::json([
                    'success' => false,
                    'error' => 'File upload failed with error code ' . $uploadErr . '.',
                ], 422);
                return;
            }

            $originalName = basename((string) ($uploaded['name'] ?? 'document.txt'));
            $ext = strtolower((string) pathinfo($originalName, PATHINFO_EXTENSION));
            $allowedExtensions = ['pdf', 'txt', 'md', 'py', 'php'];
            if (!in_array($ext, $allowedExtensions, true)) {
                Response::json([
                    'success' => false,
                    'error' => 'Unsupported file type. Allowed extensions: .pdf, .txt, .md, .py, .php.',
                ], 422);
                return;
            }

            $fileSize = (int) ($uploaded['size'] ?? 0);
            if ($fileSize <= 0 || $fileSize > 10 * 1024 * 1024) {
                Response::json([
                    'success' => false,
                    'error' => 'File size must be between 1 byte and 10 MB.',
                ], 422);
                return;
            }

            $rawMessage = $_POST['message'] ?? ($request->body['message'] ?? '');
            $message = is_string($rawMessage) && trim($rawMessage) !== ''
                ? trim($rawMessage)
                : "Analyze this file ({$originalName}).";

            $rawHistory = $_POST['history'] ?? ($request->body['history'] ?? []);
            if (is_string($rawHistory)) {
                $decodedHist = json_decode($rawHistory, true);
                $rawHistory = is_array($decodedHist) ? $decodedHist : [];
            }
            $history = $this->automationService->normalizeHistory($rawHistory);

            $rawLang = $_POST['language'] ?? ($request->body['language'] ?? 'auto');
            $preferredLang = is_string($rawLang) && trim($rawLang) !== '' ? trim($rawLang) : 'auto';
            $userId = $this->resolveOptionalUserId($request);

            $rawConversationId = $_POST['conversation_id'] ?? ($request->body['conversation_id'] ?? null);
            $conversationId = is_int($rawConversationId)
                ? $rawConversationId
                : (is_string($rawConversationId) && ctype_digit($rawConversationId) ? (int) $rawConversationId : null);

            $mimeType = (string) ($uploaded['type'] ?? 'application/octet-stream');
            $tmpPath = (string) $uploaded['tmp_name'];

            $upstream = $this->aiService->sendFileToChatEndpoint(
                $tmpPath,
                $originalName,
                $mimeType,
                $message,
                $history,
                $preferredLang
            );

            $displayReply = '';
            $spokenReply = '';
            $detectedLang = $preferredLang !== 'auto' ? $preferredLang : 'en-IN';
            $extractedExcerpts = [];

            if ($upstream['result'] !== null) {
                $rawReply = (string) $upstream['result']['reply'];
                $displayReply = $this->automationService->toDisplayMarkdown($rawReply);
                $spokenReply = $this->automationService->toSpokenText($rawReply);
                if (!empty($upstream['result']['detected_lang'])) {
                    $detectedLang = (string) $upstream['result']['detected_lang'];
                }
            } else {
                // Fallback if upstream Colab server hasn't exposed /chat/file yet
                $bytes = @file_get_contents($tmpPath);
                $attachmentList = [
                    [
                        'name' => $originalName,
                        'kind' => 'document',
                        'extension' => $ext,
                        'size_bytes' => $fileSize,
                        'content_base64' => is_string($bytes) ? base64_encode($bytes) : '',
                    ],
                ];
                $attachmentInfo = $this->documentExtractor->buildAttachmentContext($attachmentList);
                $extractedExcerpts = $attachmentInfo['extracted_excerpts'];
                $documentContext = $attachmentInfo['context_text'];

                if ($documentContext === '' && $attachmentInfo['unreadable_documents'] !== []) {
                    $noticeReply = "I received {$originalName}, but no selectable text could be extracted from it (it may be a scanned image or password-protected PDF).";
                    Response::json([
                        'success' => true,
                        'reply' => $noticeReply,
                        'spoken_reply' => $noticeReply,
                        'detected_lang' => 'en-IN',
                        'filename' => $originalName,
                        'action' => null,
                        'requires_approval' => false,
                        'audio_base64' => null,
                    ], 200);
                    return;
                }

                $turn = $this->automationService->processConversationTurn(
                    $this->aiService,
                    $message,
                    $history,
                    $preferredLang,
                    $userId,
                    360,
                    0.45,
                    $documentContext
                );
                $displayReply = (string) $turn['reply'];
                $spokenReply = (string) $turn['spoken_reply'];
                $detectedLang = (string) $turn['detected_lang'];
            }

            $storedUserMsg = "[Attached file: {$originalName}]\n{$message}";
            $persistedConversation = $this->persistExchangeSafely(
                $userId,
                $conversationId,
                $storedUserMsg,
                $displayReply
            );

            $responsePayload = [
                'success' => true,
                'reply' => $displayReply,
                'spoken_reply' => $spokenReply,
                'detected_lang' => $detectedLang,
                'filename' => $originalName,
                'action' => null,
                'requires_approval' => false,
                'audio_base64' => null,
            ];
            if ($extractedExcerpts !== []) {
                $responsePayload['extracted_excerpts'] = $extractedExcerpts;
            }
            if ($persistedConversation !== null) {
                $responsePayload['conversation'] = $persistedConversation;
            }

            Response::json($responsePayload, 200);
        } catch (HttpException $exception) {
            Response::json([
                'success' => false,
                'error' => $exception->getMessage(),
            ], $exception->statusCode);
        } catch (Throwable $exception) {
            error_log('[Chat File Error] ' . $exception->getMessage());
            Response::json([
                'success' => false,
                'error' => 'Unable to process uploaded file right now.',
            ], 500);
        }
    }

    private function beginSseResponse(): void
    {
        if (function_exists('ini_set')) {
            @ini_set('zlib.output_compression', '0');
            @ini_set('output_buffering', 'off');
        }
        while (ob_get_level() > 0) {
            @ob_end_flush();
        }
        if (function_exists('ob_implicit_flush')) {
            ob_implicit_flush(true);
        }
        if (!headers_sent()) {
            http_response_code(200);
            header('Content-Type: text/event-stream; charset=utf-8');
            header('Cache-Control: no-cache, no-transform');
            header('Connection: keep-alive');
            header('X-Accel-Buffering: no');
        }
    }

    /**
     * @param array<string, mixed> $payload
     */
    private function emitSseJson(array $payload): void
    {
        $encoded = json_encode($payload, JSON_UNESCAPED_UNICODE | JSON_UNESCAPED_SLASHES);
        if ($encoded !== false) {
            echo "data: {$encoded}\n\n";
            @flush();
        }
    }

    /**
     * Persists a completed user/assistant turn for either an authenticated user or guest session.
     *
     * @return array<string, mixed>|null
     */
    private function persistExchangeSafely(
        ?int $userId,
        ?int $conversationId,
        string $userMessage,
        string $assistantReply
    ): ?array {
        if ($userId !== null) {
            try {
                return $this->conversationService->appendExchange(
                    $userId,
                    $conversationId,
                    $userMessage,
                    $assistantReply
                );
            } catch (Throwable $exception) {
                if (str_contains($exception->getMessage(), '2006') ||
                    str_contains(strtolower($exception->getMessage()), 'gone away')) {
                    try {
                        Database::reconnect();
                        return $this->conversationService->appendExchange(
                            $userId,
                            $conversationId,
                            $userMessage,
                            $assistantReply
                        );
                    } catch (Throwable $retryException) {
                        error_log('[Auth Chat Persistence Skipped Retry] ' . $retryException->getMessage());
                    }
                } else {
                    error_log('[Auth Chat Persistence Skipped] ' . $exception->getMessage());
                }
            }
            return null;
        }

        $this->automationService->persistConversationExchange(
            null,
            $conversationId,
            $userMessage,
            $assistantReply
        );
        return null;
    }

    private function resolveOptionalUserId(Request $request): ?int
    {
        $bearerToken = $request->bearerToken();
        if ($bearerToken === null) {
            return null;
        }
        try {
            $user = $this->authService->authenticateToken($bearerToken);
            return $user['id'];
        } catch (Throwable) {
            return null;
        }
    }
}
