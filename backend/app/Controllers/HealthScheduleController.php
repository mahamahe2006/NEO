<?php

declare(strict_types=1);

namespace NeoAi\Controllers;

use NeoAi\Core\HttpException;
use NeoAi\Core\Request;
use NeoAi\Core\Response;
use NeoAi\Services\AuthService;
use NeoAi\Services\HealthScheduleService;
use Throwable;

/**
 * Authenticated CRUD + toggle endpoints for user-scoped Smart Health Schedules.
 */
final class HealthScheduleController
{
    public function __construct(
        private readonly AuthService $authService = new AuthService(),
        private readonly HealthScheduleService $scheduleService = new HealthScheduleService()
    ) {
    }

    public function index(Request $request): void
    {
        try {
            $user = $this->requireUser($request);
            $schedules = $this->scheduleService->listForUser((int) $user['id']);
            Response::json([
                'success' => true,
                'schedules' => $schedules,
            ], 200);
        } catch (HttpException $exception) {
            $this->errorResponse($exception);
        } catch (Throwable $exception) {
            error_log('[HealthSchedule Index Error] ' . $exception->getMessage());
            Response::json(['success' => false, 'error' => 'Unable to load health schedules.'], 500);
        }
    }

    public function create(Request $request): void
    {
        try {
            $user = $this->requireUser($request);
            $schedule = $this->scheduleService->upsertForUser((int) $user['id'], $request->body);
            Response::json([
                'success' => true,
                'schedule' => $schedule,
            ], 201);
        } catch (HttpException $exception) {
            $this->errorResponse($exception);
        } catch (Throwable $exception) {
            error_log('[HealthSchedule Create Error] ' . $exception->getMessage());
            Response::json(['success' => false, 'error' => 'Unable to save health schedule.'], 500);
        }
    }

    public function update(Request $request): void
    {
        try {
            $user = $this->requireUser($request);
            $id = $this->parseRouteId($request);
            $schedule = $this->scheduleService->upsertForUser((int) $user['id'], $request->body, $id);
            Response::json([
                'success' => true,
                'schedule' => $schedule,
            ], 200);
        } catch (HttpException $exception) {
            $this->errorResponse($exception);
        } catch (Throwable $exception) {
            error_log('[HealthSchedule Update Error] ' . $exception->getMessage());
            Response::json(['success' => false, 'error' => 'Unable to update health schedule.'], 500);
        }
    }

    public function toggle(Request $request): void
    {
        try {
            $user = $this->requireUser($request);
            $id = $this->parseRouteId($request);
            if (!array_key_exists('enabled', $request->body)) {
                throw new HttpException('enabled boolean flag is required.', 422);
            }
            $enabled = $request->body['enabled'] === true
                || $request->body['enabled'] === 1
                || $request->body['enabled'] === '1';
            $schedule = $this->scheduleService->toggleForUser((int) $user['id'], $id, $enabled);
            Response::json([
                'success' => true,
                'schedule' => $schedule,
            ], 200);
        } catch (HttpException $exception) {
            $this->errorResponse($exception);
        } catch (Throwable $exception) {
            error_log('[HealthSchedule Toggle Error] ' . $exception->getMessage());
            Response::json(['success' => false, 'error' => 'Unable to toggle health schedule.'], 500);
        }
    }

    public function destroy(Request $request): void
    {
        try {
            $user = $this->requireUser($request);
            $id = $this->parseRouteId($request);
            $this->scheduleService->deleteForUser((int) $user['id'], $id);
            Response::json([
                'success' => true,
                'message' => 'Health schedule deleted.',
            ], 200);
        } catch (HttpException $exception) {
            $this->errorResponse($exception);
        } catch (Throwable $exception) {
            error_log('[HealthSchedule Delete Error] ' . $exception->getMessage());
            Response::json(['success' => false, 'error' => 'Unable to delete health schedule.'], 500);
        }
    }

    /**
     * @return array<string, mixed>
     */
    private function requireUser(Request $request): array
    {
        $token = $request->bearerToken();
        if ($token === null) {
            throw new HttpException('Unauthorized: Bearer token is required.', 401);
        }
        return $this->authService->authenticateToken($token);
    }

    private function parseRouteId(Request $request): int
    {
        $raw = $request->params['id'] ?? '';
        if ($raw === '' || !ctype_digit((string) $raw)) {
            throw new HttpException('Invalid health schedule id.', 422);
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
