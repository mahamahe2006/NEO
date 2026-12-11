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
     * Expects: { "fullName": "...", "email": "...", "password": "..." }
     */
    public function signup(Request $request): void
    {
        try {
            $rawName = $request->body['fullName'] ?? $request->body['name'] ?? '';
            $rawEmail = $request->body['email'] ?? '';
            $rawPassword = $request->body['password'] ?? '';

            $result = $this->authService->register(
                is_string($rawName) ? $rawName : '',
                is_string($rawEmail) ? $rawEmail : '',
                is_string($rawPassword) ? $rawPassword : ''
            );

            Response::json([
                'success' => true,
                'message' => 'Account created successfully.',
                'token' => $result['token'],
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
     * Expects: { "email": "...", "password": "..." }
     */
    public function login(Request $request): void
    {
        try {
            $rawEmail = $request->body['email'] ?? '';
            $rawPassword = $request->body['password'] ?? '';

            $result = $this->authService->login(
                is_string($rawEmail) ? $rawEmail : '',
                is_string($rawPassword) ? $rawPassword : ''
            );

            Response::json([
                'success' => true,
                'message' => 'Signed in successfully.',
                'token' => $result['token'],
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

            $user = $this->authService->authenticateToken($token);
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
