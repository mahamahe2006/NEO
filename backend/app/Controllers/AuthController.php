<?php

declare(strict_types=1);

namespace NeoAi\Controllers;

use NeoAi\Core\HttpException;
use NeoAi\Core\Request;
use NeoAi\Core\Response;
use NeoAi\Services\AuthService;
use Throwable;

/**
 * Handles Sign Up, Sign In, active session inspection, and password resets.
 */
final class AuthController
{
    public function __construct(
        private readonly AuthService $authService = new AuthService()
    ) {
    }

    /**
     * POST /api/auth/signup
     * Expects: { "fullName": "...", "email": "...", "password": "...", "deviceId": "...", "deviceName": "...", "platform": "..." }
     */
    public function signup(Request $request): void
    {
        try {
            $rawName = $request->body['fullName'] ?? $request->body['name'] ?? '';
            $rawEmail = $request->body['email'] ?? '';
            $rawPassword = $request->body['password'] ?? '';
            $deviceId = $request->body['deviceId'] ?? $request->body['device_id'] ?? '';
            $deviceName = $request->body['deviceName'] ?? $request->body['device_name'] ?? '';
            $platform = $request->body['platform'] ?? '';

            $result = $this->authService->register(
                is_string($rawName) ? $rawName : '',
                is_string($rawEmail) ? $rawEmail : '',
                is_string($rawPassword) ? $rawPassword : '',
                is_string($deviceId) ? $deviceId : '',
                is_string($deviceName) ? $deviceName : '',
                is_string($platform) ? $platform : ''
            );

            Response::json([
                'success' => true,
                'message' => 'Account created successfully.',
                'token' => $result['token'],
                'accessToken' => $result['accessToken'],
                'refreshToken' => $result['refreshToken'],
                'expiresIn' => $result['expiresIn'],
                'refreshExpiresIn' => $result['refreshExpiresIn'],
                'sessionId' => $result['sessionId'],
                'user' => $result['user'],
            ], 201);
        } catch (HttpException $exception) {
            Response::json([
                'success' => false,
                'error' => $exception->getMessage(),
            ], $exception->statusCode);
        } catch (Throwable $exception) {
            error_log('[Auth Signup Error] ' . $exception->getMessage());
            Response::json([
                'success' => false,
                'error' => 'Unable to create account right now.',
            ], 500);
        }
    }

    /**
     * POST /api/auth/login
     * Expects: { "email": "...", "password": "...", "deviceId": "...", "deviceName": "...", "platform": "..." }
     */
    public function login(Request $request): void
    {
        try {
            $rawEmail = $request->body['email'] ?? '';
            $rawPassword = $request->body['password'] ?? '';
            $deviceId = $request->body['deviceId'] ?? $request->body['device_id'] ?? '';
            $deviceName = $request->body['deviceName'] ?? $request->body['device_name'] ?? '';
            $platform = $request->body['platform'] ?? '';

            $result = $this->authService->login(
                is_string($rawEmail) ? $rawEmail : '',
                is_string($rawPassword) ? $rawPassword : '',
                is_string($deviceId) ? $deviceId : '',
                is_string($deviceName) ? $deviceName : '',
                is_string($platform) ? $platform : ''
            );

            Response::json([
                'success' => true,
                'message' => 'Signed in successfully.',
                'token' => $result['token'],
                'accessToken' => $result['accessToken'],
                'refreshToken' => $result['refreshToken'],
                'expiresIn' => $result['expiresIn'],
                'refreshExpiresIn' => $result['refreshExpiresIn'],
                'sessionId' => $result['sessionId'],
                'user' => $result['user'],
            ], 200);
        } catch (HttpException $exception) {
            Response::json([
                'success' => false,
                'error' => $exception->getMessage(),
            ], $exception->statusCode);
        } catch (Throwable $exception) {
            error_log('[Auth Login Error] ' . $exception->getMessage());
            Response::json([
                'success' => false,
                'error' => 'Unable to sign in right now.',
            ], 500);
        }
    }

    /**
     * POST /api/auth/refresh
     * Expects: { "refreshToken": "...", "deviceId": "..." }
     */
    public function refresh(Request $request): void
    {
        try {
            $rawRefresh = $request->body['refreshToken'] ?? $request->body['refresh_token'] ?? '';
            $deviceId = $request->body['deviceId'] ?? $request->body['device_id'] ?? '';

            $result = $this->authService->refreshSession(
                is_string($rawRefresh) ? $rawRefresh : '',
                is_string($deviceId) ? $deviceId : ''
            );

            Response::json([
                'success' => true,
                'message' => 'Session refreshed.',
                'token' => $result['token'],
                'accessToken' => $result['accessToken'],
                'refreshToken' => $result['refreshToken'],
                'expiresIn' => $result['expiresIn'],
                'refreshExpiresIn' => $result['refreshExpiresIn'],
                'sessionId' => $result['sessionId'],
                'user' => $result['user'],
            ], 200);
        } catch (HttpException $exception) {
            Response::json([
                'success' => false,
                'error' => $exception->getMessage(),
            ], $exception->statusCode);
        } catch (Throwable $exception) {
            error_log('[Auth Refresh Error] ' . $exception->getMessage());
            Response::json([
                'success' => false,
                'error' => 'Unable to refresh session right now.',
            ], 500);
        }
    }

    /**
     * POST /api/auth/logout
     * Expects: Optional Authorization Bearer <token> and/or { "refreshToken": "..." }
     */
    public function logout(Request $request): void
    {
        try {
            $accessToken = $request->bearerToken();
            $rawRefresh = $request->body['refreshToken'] ?? $request->body['refresh_token'] ?? null;
            $this->authService->logoutSession(
                $accessToken,
                is_string($rawRefresh) ? $rawRefresh : null
            );

            Response::json([
                'success' => true,
                'message' => 'Signed out cleanly from this device.',
            ], 200);
        } catch (HttpException $exception) {
            Response::json([
                'success' => false,
                'error' => $exception->getMessage(),
            ], $exception->statusCode);
        } catch (Throwable $exception) {
            error_log('[Auth Logout Error] ' . $exception->getMessage());
            Response::json([
                'success' => false,
                'error' => 'Unable to sign out right now.',
            ], 500);
        }
    }

    /**
     * GET /api/auth/me
     * Expects: Authorization: Bearer <token>
     */
    public function me(Request $request): void
    {
        try {
            $token = $request->bearerToken();
            if ($token === null) {
                throw new HttpException('Authorization token is required.', 401);
            }

            $user = $this->authService->authenticateToken($token, allowSessionCache: true);
            Response::json([
                'success' => true,
                'user' => $user,
            ], 200);
        } catch (HttpException $exception) {
            Response::json([
                'success' => false,
                'error' => $exception->getMessage(),
            ], $exception->statusCode);
        } catch (Throwable $exception) {
            error_log('[Auth Me Error] ' . $exception->getMessage());
            Response::json([
                'success' => false,
                'error' => 'Unable to verify session.',
            ], 500);
        }
    }

    /**
     * POST /api/auth/forgot-password
     * Expects: { "email": "..." }
     */
    public function forgotPassword(Request $request): void
    {
        try {
            $rawEmail = $request->body['email'] ?? '';
            $this->authService->requestPasswordReset(
                is_string($rawEmail) ? $rawEmail : ''
            );

            Response::json([
                'success' => true,
                'message' => 'If an account exists for this email, password reset instructions have been sent.',
            ], 200);
        } catch (HttpException $exception) {
            Response::json([
                'success' => false,
                'error' => $exception->getMessage(),
            ], $exception->statusCode);
        } catch (Throwable $exception) {
            error_log('[Auth Reset Error] ' . $exception->getMessage());
            Response::json([
                'success' => false,
                'error' => 'Unable to process password reset request.',
            ], 500);
        }
    }
}
