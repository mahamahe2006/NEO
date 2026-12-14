<?php

declare(strict_types=1);

namespace NeoAi\Controllers;

use NeoAi\Core\HttpException;
use NeoAi\Core\Request;
use NeoAi\Core\Response;
use NeoAi\Services\AgentAutomationService;
use NeoAi\Services\AiService;
use NeoAi\Services\AuthService;
use Throwable;

/**
 * Handles Siri/Alexa voice & automation turns and MySQL-backed agent_actions workflows.
 */
final class AgentController
{
    public function __construct(
        private readonly AiService $aiService = new AiService(),
        private readonly AgentAutomationService $automationService = new AgentAutomationService(),
        private readonly AuthService $authService = new AuthService()
    ) {
    }

    /**
     * POST /api/agent/turn
     * Expects: { "message": "...", "history": [...], "language": "auto"|"en-IN"|"ta-IN", "source": "voice"|"chat" }
     */
    public function processTurn(Request $request): void
    {
        try {
            $rawMessage = $request->body['message'] ?? '';
            $message = is_string($rawMessage) ? trim($rawMessage) : '';
            if ($message === '') {
                Response::json([
                    'success' => false,
                    'error' => 'Message or voice transcript is required.',
                ], 422);
                return;
            }

            $history = $this->automationService->normalizeHistory($request->body['history'] ?? []);
            $rawLang = $request->body['language'] ?? 'auto';
            $preferredLang = is_string($rawLang) && trim($rawLang) !== '' ? trim($rawLang) : 'auto';
            $userId = $this->resolveOptionalUserId($request);

            $turn = $this->automationService->processConversationTurn(
                $this->aiService,
                $message,
                $history,
                $preferredLang,
                $userId,
                220,
                0.6
            );

            $this->automationService->persistConversationExchange(
                $userId,
                null,
                $message,
                (string) $turn['reply']
            );

            Response::json([
                'success' => true,
                'reply' => $turn['reply'],
                'spoken_reply' => $turn['spoken_reply'],
                'detected_lang' => $turn['detected_lang'],
                'action' => $turn['action'],
                'requires_approval' => $turn['requires_approval'],
                'audio_base64' => $turn['audio_base64'] ?? null,
            ], 200);
        } catch (HttpException $exception) {
            Response::json([
                'success' => false,
                'error' => $exception->getMessage(),
            ], $exception->statusCode);
        } catch (Throwable $exception) {
            error_log('[Agent Turn Error] ' . $exception->getMessage());
            Response::json([
                'success' => false,
                'error' => 'Unable to process voice/automation request right now.',
            ], 500);
        }
    }

    /**
     * GET /api/actions
     * Optional query: ?action_name=create_reminder&limit=15
     */
    public function listActions(Request $request): void
    {
        try {
            $userId = $this->resolveOptionalUserId($request);
            $limit = isset($request->query['limit']) && ctype_digit($request->query['limit'])
                ? (int) $request->query['limit']
                : 15;
            $actionName = isset($request->query['action_name']) && trim($request->query['action_name']) !== ''
                ? trim($request->query['action_name'])
                : null;

            $items = $this->automationService->listRecentActions($userId, $limit, $actionName);
            Response::json([
                'success' => true,
                'actions' => $items,
            ], 200);
        } catch (Throwable $exception) {
            error_log('[List Actions Error] ' . $exception->getMessage());
            Response::json([
                'success' => false,
                'error' => 'Unable to load saved actions.',
            ], 500);
        }
    }

    /**
     * POST /api/actions/status
     * Expects: { "action_id": 12, "approval_status": "approved"|"rejected", "execution_status": "succeeded"|"failed"|"cancelled" }
     */
    public function updateActionStatus(Request $request): void
    {
        try {
            $rawId = $request->body['action_id'] ?? 0;
            $actionId = is_numeric($rawId) ? (int) $rawId : 0;
            if ($actionId <= 0) {
                Response::json([
                    'success' => false,
                    'error' => 'Valid action_id is required.',
                ], 422);
                return;
            }

            $approvalStatus = isset($request->body['approval_status']) && is_string($request->body['approval_status'])
                ? trim($request->body['approval_status'])
                : null;
            $executionStatus = isset($request->body['execution_status']) && is_string($request->body['execution_status'])
                ? trim($request->body['execution_status'])
                : null;

            $userId = $this->resolveOptionalUserId($request);
            $outcome = $this->automationService->updateActionStatus(
                $actionId,
                $userId,
                $approvalStatus,
                $executionStatus
            );

            if (!$outcome['updated']) {
                Response::json([
                    'success' => false,
                    'error' => $outcome['message'] ?? 'Action update skipped.',
                ], 404);
                return;
            }

            Response::json([
                'success' => true,
                'message' => $outcome['message'] ?? 'Action status updated.',
            ], 200);
        } catch (Throwable $exception) {
            error_log('[Update Action Error] ' . $exception->getMessage());
            Response::json([
                'success' => false,
                'error' => 'Unable to update action status.',
            ], 500);
        }
    }

    /**
     * POST /api/ai/tunnel
     * Expects: { "url": "https://xxxx.trycloudflare.com" }
     */
    public function updateAiTunnel(Request $request): void
    {
        try {
            $rawUrl = $request->body['url'] ?? '';
            $url = is_string($rawUrl) ? trim($rawUrl) : '';
            $outcome = $this->automationService->updateAiTunnelUrl($url);

            Response::json([
                'success' => $outcome['ok'],
                'message' => $outcome['message'],
                'url' => $outcome['url'] ?? null,
            ], $outcome['status']);
        } catch (Throwable $exception) {
            error_log('[Update AI Tunnel Error] ' . $exception->getMessage());
            Response::json([
                'success' => false,
                'error' => 'Unable to update AI tunnel URL.',
            ], 500);
        }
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
