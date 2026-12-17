<?php

declare(strict_types=1);

namespace NeoAi\Controllers;

use NeoAi\Core\HttpException;
use NeoAi\Core\Request;
use NeoAi\Core\Response;
use NeoAi\Services\AuthService;
use NeoAi\Services\ProfileService;
use Throwable;

/**
 * Exposes authenticated REST endpoints for fetching and updating the user's
 * MySQL personal profile (`user_personal_info`, `users`, `user_memories`).
 */
final class ProfileController
{
    public function __construct(
        private readonly AuthService $authService = new AuthService(),
        private readonly ProfileService $profileService = new ProfileService()
    ) {
    }

    /**
     * GET /api/profile
     */
    public function show(Request $request): void
    {
        try {
            $user = $this->requireUser($request);
            $data = $this->profileService->getPersonalInfo($user['id']);
            Response::json([
                'success' => true,
                'profile' => $data['profile'],
                'memories' => $data['memories'],
                'stats' => $data['stats'],
            ], 200);
        } catch (HttpException $exception) {
            $this->errorResponse($exception);
        } catch (Throwable $exception) {
            error_log('[Profile Show Error] ' . $exception->getMessage());
            Response::json([
                'success' => false,
                'error' => 'Unable to load personal information.',
            ], 500);
        }
    }

    /**
     * PUT|POST|PATCH /api/profile
     */
    public function update(Request $request): void
    {
        try {
            $user = $this->requireUser($request);
            $data = $this->profileService->updatePersonalInfo($user['id'], $request->body);
            Response::json([
                'success' => true,
                'message' => 'Personal information saved to database.',
                'profile' => $data['profile'],
                'memories' => $data['memories'],
                'stats' => $data['stats'],
            ], 200);
        } catch (HttpException $exception) {
            $this->errorResponse($exception);
        } catch (Throwable $exception) {
            error_log('[Profile Update Error] ' . $exception->getMessage());
            Response::json([
                'success' => false,
                'error' => 'Unable to save personal information.',
            ], 500);
        }
    }

    /**
     * POST /api/profile/memories
     * Expects: { "memory_text": "...", "category": "personal" }
     */
    public function addMemory(Request $request): void
    {
        try {
            $user = $this->requireUser($request);
            $rawText = $request->body['memory_text'] ?? $request->body['text'] ?? '';
            $rawCategory = $request->body['category'] ?? 'personal';
            $memory = $this->profileService->addMemory(
                $user['id'],
                is_string($rawText) ? $rawText : '',
                is_string($rawCategory) ? $rawCategory : 'personal'
            );

            Response::json([
                'success' => true,
                'message' => 'Saved to personal memory.',
                'memory' => $memory,
            ], 201);
        } catch (HttpException $exception) {
            $this->errorResponse($exception);
        } catch (Throwable $exception) {
            error_log('[Profile Add Memory Error] ' . $exception->getMessage());
            Response::json([
                'success' => false,
                'error' => 'Unable to save personal memory.',
            ], 500);
        }
    }

    /**
     * DELETE /api/profile/memories/{id}
     */
    public function deleteMemory(Request $request): void
    {
        try {
            $user = $this->requireUser($request);
            $rawId = $request->params['id'] ?? '';
            $memoryId = ctype_digit($rawId) ? (int) $rawId : 0;
            $this->profileService->deleteMemory($user['id'], $memoryId);

            Response::json([
                'success' => true,
                'message' => 'Personal memory removed.',
            ], 200);
        } catch (HttpException $exception) {
            $this->errorResponse($exception);
        } catch (Throwable $exception) {
            error_log('[Profile Delete Memory Error] ' . $exception->getMessage());
            Response::json([
                'success' => false,
                'error' => 'Unable to delete personal memory.',
            ], 500);
        }
    }

    /**
     * @return array{id: int, fullName: string, email: string}
     * @throws HttpException
     */
    private function requireUser(Request $request): array
    {
        $token = $request->bearerToken();
        if ($token === null) {
            throw new HttpException('Sign in is required to access personal information.', 401);
        }
        return $this->authService->authenticateToken($token);
    }

    private function errorResponse(HttpException $exception): void
    {
        Response::json([
            'success' => false,
            'error' => $exception->getMessage(),
        ], $exception->statusCode);
    }
}
