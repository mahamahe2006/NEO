<?php

declare(strict_types=1);

namespace NeoAi\Controllers;

use NeoAi\Core\HttpException;
use NeoAi\Core\Request;
use NeoAi\Core\Response;
use NeoAi\Services\AuthService;
use NeoAi\Services\ConversationService;
use Throwable;

/**
 * Exposes authenticated REST endpoints for listing, opening, renaming, and
 * deleting persisted NEO AI conversation history.
 */
final class ConversationController
{
    public function __construct(
        private readonly AuthService $authService = new AuthService(),
        private readonly ConversationService $conversationService = new ConversationService()
    ) {
    }

    /**
     * GET /api/conversations
     */
    public function index(Request $request): void
    {
        try {
            $user = $this->requireUser($request);
            $conversations = $this->conversationService->listForUser($user['id']);
            Response::json([
                'success' => true,
                'conversations' => $conversations,
            ], 200);
        } catch (HttpException $exception) {
            $this->errorResponse($exception);
        } catch (Throwable $exception) {
            error_log('[Conversations Index Error] ' . $exception->getMessage());
            Response::json(['success' => false, 'error' => 'Unable to load conversations.'], 500);
        }
    }

    /**
     * POST /api/conversations
     */
    public function create(Request $request): void
    {
        try {
            $user = $this->requireUser($request);
            $rawTitle = $request->body['title'] ?? 'New Chat';
            $conversation = $this->conversationService->createForUser(
                $user['id'],
                is_string($rawTitle) ? $rawTitle : 'New Chat'
            );
            Response::json([
                'success' => true,
                'conversation' => $conversation,
            ], 201);
        } catch (HttpException $exception) {
            $this->errorResponse($exception);
        } catch (Throwable $exception) {
            error_log('[Conversations Create Error] ' . $exception->getMessage());
            Response::json(['success' => false, 'error' => 'Unable to create conversation.'], 500);
        }
    }

    /**
     * GET /api/conversations/{id}
     */
    public function show(Request $request): void
    {
        try {
            $user = $this->requireUser($request);
            $id = $this->parseIdParam($request);
            $payload = $this->conversationService->getForUser($user['id'], $id);
            Response::json([
                'success' => true,
                'conversation' => $payload['conversation'],
                'messages' => $payload['messages'],
            ], 200);
        } catch (HttpException $exception) {
            $this->errorResponse($exception);
        } catch (Throwable $exception) {
            error_log('[Conversations Show Error] ' . $exception->getMessage());
            Response::json(['success' => false, 'error' => 'Unable to load conversation.'], 500);
        }
    }

    /**
     * PATCH /api/conversations/{id}
     */
    public function rename(Request $request): void
    {
        try {
            $user = $this->requireUser($request);
            $id = $this->parseIdParam($request);
            $rawTitle = $request->body['title'] ?? '';
            $conversation = $this->conversationService->renameForUser(
                $user['id'],
                $id,
                is_string($rawTitle) ? $rawTitle : ''
            );
            Response::json([
                'success' => true,
                'conversation' => $conversation,
            ], 200);
        } catch (HttpException $exception) {
            $this->errorResponse($exception);
        } catch (Throwable $exception) {
            error_log('[Conversations Rename Error] ' . $exception->getMessage());
            Response::json(['success' => false, 'error' => 'Unable to rename conversation.'], 500);
        }
    }

    /**
     * DELETE /api/conversations/{id}
     */
    public function destroy(Request $request): void
    {
        try {
            $user = $this->requireUser($request);
            $id = $this->parseIdParam($request);
            $this->conversationService->deleteForUser($user['id'], $id);
            Response::json([
                'success' => true,
                'message' => 'Conversation deleted.',
            ], 200);
        } catch (HttpException $exception) {
            $this->errorResponse($exception);
        } catch (Throwable $exception) {
            error_log('[Conversations Delete Error] ' . $exception->getMessage());
            Response::json(['success' => false, 'error' => 'Unable to delete conversation.'], 500);
        }
    }

    /**
     * @return array{id: int, fullName: string, email: string}
     */
    private function requireUser(Request $request): array
    {
        $token = $request->bearerToken();
        if ($token === null) {
            throw new HttpException('Authorization token is required.', 401);
        }
        return $this->authService->authenticateToken($token);
    }

    private function parseIdParam(Request $request): int
    {
        $raw = $request->params['id'] ?? '';
        if ($raw === '' || !ctype_digit($raw)) {
            throw new HttpException('Invalid conversation ID.', 400);
        }
        return (int) $raw;
    }

    private function errorResponse(HttpException $exception): void
    {
        Response::json([
            'success' => false,
            'error' => $exception->getMessage(),
        ], $exception->statusCode);
    }
}
