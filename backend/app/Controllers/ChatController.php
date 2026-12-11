<?php

declare(strict_types=1);

namespace NeoAi\Controllers;

use NeoAi\Core\HttpException;
use NeoAi\Core\Request;
use NeoAi\Core\Response;
use NeoAi\Services\AgentAutomationService;
use NeoAi\Services\AiService;
use NeoAi\Services\AssistantService;
use NeoAi\Services\TokenService;
use Throwable;

/**
 * Handles live AI chat (Kaggle Qwen3 + LoRA), optional MySQL persistence,
 * automation actions, and curated Explore topics.
 */
final class ChatController
{
    public function __construct(
        private readonly AiService $aiService = new AiService(),
        private readonly AssistantService $assistantService = new AssistantService(),
        private readonly AgentAutomationService $automationService = new AgentAutomationService(),
        private readonly TokenService $tokenService = new TokenService()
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
            $userId = $this->tokenService->extractUserIdFromGlobals();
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
            $userId = $this->tokenService->extractUserIdFromGlobals();

            $turn = $this->automationService->processConversationTurn(
                $this->aiService,
                $message,
                $history,
                $preferredLang,
                $userId,
                256,
                0.7
            );
            $reply = (string) $turn['reply'];

            $conversationId = $request->body['conversation_id'] ?? null;
            $this->automationService->persistConversationExchange(
                $userId,
                is_int($conversationId) ? $conversationId : null,
                $message,
                $reply
            );

            Response::json([
                'success' => true,
                'reply' => $reply,
                'spoken_reply' => $turn['spoken_reply'],
                'detected_lang' => $turn['detected_lang'],
                'action' => $turn['action'],
                'requires_approval' => $turn['requires_approval'],
            ], 200);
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
}
