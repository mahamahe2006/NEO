<?php

declare(strict_types=1);

namespace NeoAi\Controllers;

use NeoAi\Core\HttpException;
use NeoAi\Core\Request;
use NeoAi\Core\Response;
use NeoAi\Services\AssistantService;

/**
 * Handles interactive chat and explore topic endpoints.
 */
final class ChatController
{
    public function __construct(
        private readonly AssistantService $assistantService = new AssistantService()
    ) {
    }

    /**
     * Returns curated topics for the mobile app Explore / Home view.
     */
    public function getTopics(Request $request): void
    {
        Response::json([
            'topics' => $this->assistantService->getTopics(),
        ], 200);
    }

    /**
     * Processes a user chat prompt (and optional interactive card selection).
     */
    public function postChat(Request $request): void
    {
        $rawMessage = $request->body['message'] ?? null;
        if (!is_string($rawMessage) || trim($rawMessage) === '') {
            throw new HttpException('Message is required', 400);
        }

        $message = trim($rawMessage);
        if (strlen($message) > 2000) {
            throw new HttpException('Message must be 2000 characters or less', 400);
        }

        $rawChoice = $request->body['choice'] ?? null;
        if ($rawChoice !== null && !is_string($rawChoice)) {
            throw new HttpException('Invalid choice value', 400);
        }

        $rawLanguage = $request->body['language'] ?? 'English (US)';
        $language = is_string($rawLanguage) && trim($rawLanguage) !== ''
            ? trim($rawLanguage)
            : 'English (US)';

        $result = $this->assistantService->respond($message, $rawChoice, $language);

        Response::json([
            'reply' => $result['reply'],
            'choiceCard' => $result['choiceCard'],
            'source' => 'NEO AI • PHP Backend',
            'language' => $language,
        ], 200);
    }
}
