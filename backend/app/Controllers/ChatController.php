<?php

declare(strict_types=1);

namespace NeoAi\Controllers;

use NeoAi\Config\Database;
use NeoAi\Core\HttpException;
use NeoAi\Core\Request;
use NeoAi\Core\Response;
use NeoAi\Services\AiService;
use NeoAi\Services\AssistantService;
use NeoAi\Services\AuthService;
use NeoAi\Services\ConversationService;
use Throwable;

/**
 * Handles live AI chat (Kaggle Qwen3 + LoRA), optional MySQL persistence,
 * and curated Explore topics.
 */
final class ChatController
{
    public function __construct(
        private readonly AiService $aiService = new AiService(),
        private readonly AssistantService $assistantService = new AssistantService(),
        private readonly AuthService $authService = new AuthService(),
        private readonly ConversationService $conversationService = new ConversationService()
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

            $history = $this->normalizeHistory($request->body['history'] ?? []);
            $reply = $this->aiService->generateReply($message, $history);

            $rawConversationId = $request->body['conversation_id'] ?? null;
            $conversationId = is_int($rawConversationId)
                ? $rawConversationId
                : (is_string($rawConversationId) && ctype_digit($rawConversationId) ? (int) $rawConversationId : null);

            $persistedConversation = null;
            $bearerToken = $request->bearerToken();
            if ($bearerToken !== null) {
                try {
                    $user = $this->authService->authenticateToken($bearerToken);
                    $persistedConversation = $this->conversationService->appendExchange(
                        $user['id'],
                        $conversationId,
                        $message,
                        $reply
                    );
                } catch (Throwable $exception) {
                    error_log('[Auth Chat Persistence Skipped] ' . $exception->getMessage());
                }
            } else {
                $this->tryPersistExchange($conversationId, $message, $reply);
            }

            $payload = [
                'success' => true,
                'reply' => $reply,
            ];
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
     * Normalizes optional chat history to the last 12 valid user/assistant turns.
     *
     * @return array<int, array{role: string, content: string}>
     */
    private function normalizeHistory(mixed $rawHistory): array
    {
        if (!is_array($rawHistory)) {
            return [];
        }

        $normalized = [];
        foreach ($rawHistory as $entry) {
            if (!is_array($entry)) {
                continue;
            }
            $role = isset($entry['role']) && is_string($entry['role']) ? trim($entry['role']) : '';
            $content = isset($entry['content']) && is_string($entry['content']) ? trim($entry['content']) : '';

            if (!in_array($role, ['user', 'assistant'], true) || $content === '') {
                continue;
            }
            $normalized[] = [
                'role' => $role,
                'content' => $content,
            ];
        }

        return array_slice($normalized, -12);
    }

    /**
     * Attempts best-effort MySQL logging when a valid conversation_id exists;
     * never blocks live chat if MySQL is offline or uninitialized.
     */
    private function tryPersistExchange(?int $conversationId, string $userMessage, string $aiReply): void
    {
        if ($conversationId === null || $conversationId <= 0) {
            return;
        }

        try {
            $pdo = Database::connection();
            $check = $pdo->prepare('SELECT id FROM conversations WHERE id = :id LIMIT 1');
            $check->execute([':id' => $conversationId]);
            if ($check->fetchColumn() === false) {
                return;
            }

            $insert = $pdo->prepare(
                'INSERT INTO messages (conversation_id, role, content) VALUES (:conversation_id, :role, :content)'
            );
            $insert->execute([
                ':conversation_id' => $conversationId,
                ':role' => 'user',
                ':content' => $userMessage,
            ]);
            $insert->execute([
                ':conversation_id' => $conversationId,
                ':role' => 'assistant',
                ':content' => $aiReply,
            ]);
        } catch (Throwable $exception) {
            error_log('[Chat Persistence Skipped] ' . $exception->getMessage());
        }
    }
}
