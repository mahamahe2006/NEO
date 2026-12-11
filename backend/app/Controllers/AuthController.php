<?php

declare(strict_types=1);

namespace NeoAi\Controllers;

use NeoAi\Config\Database;
use NeoAi\Core\HttpException;
use NeoAi\Core\Request;
use NeoAi\Core\Response;
use NeoAi\Services\TokenService;
use PDOException;
use Throwable;

/**
 * Handles user registration, sign-in, and password reset requests via MySQL PDO.
 */
final class AuthController
{
    public function __construct(
        private readonly TokenService $tokenService = new TokenService()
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
            $name = is_string($rawName) ? trim($rawName) : '';
            $rawEmail = $request->body['email'] ?? '';
            $email = is_string($rawEmail) ? strtolower(trim($rawEmail)) : '';
            $rawPassword = $request->body['password'] ?? '';
            $password = is_string($rawPassword) ? $rawPassword : '';

            if (strlen($name) < 2 || strlen($name) > 120) {
                Response::json([
                    'error' => 'Full name must be between 2 and 120 characters.',
                ], 422);
                return;
            }

            if (filter_var($email, FILTER_VALIDATE_EMAIL) === false || strlen($email) > 191) {
                Response::json([
                    'error' => 'Please enter a valid email address.',
                ], 422);
                return;
            }

            if (
                strlen($password) < 8 ||
                !preg_match('/[A-Z]/', $password) ||
                !preg_match('/[0-9]/', $password)
            ) {
                Response::json([
                    'error' => 'Password must be at least 8 characters and include an uppercase letter and a number.',
                ], 422);
                return;
            }

            $pdo = Database::connection();

            $existing = $pdo->prepare('SELECT id FROM users WHERE email = :email LIMIT 1');
            $existing->execute([':email' => $email]);
            if ($existing->fetchColumn() !== false) {
                Response::json([
                    'error' => 'An account with this email already exists. Please sign in.',
                ], 409);
                return;
            }

            $passwordHash = password_hash($password, PASSWORD_DEFAULT);

            $insert = $pdo->prepare(
                'INSERT INTO users (name, email, password_hash) VALUES (:name, :email, :password_hash)'
            );
            $insert->execute([
                ':name' => $name,
                ':email' => $email,
                ':password_hash' => $passwordHash,
            ]);

            $userId = (int) $pdo->lastInsertId();

            try {
                $prefStmt = $pdo->prepare(
                    'INSERT INTO user_preferences (user_id) VALUES (:user_id)'
                );
                $prefStmt->execute([':user_id' => $userId]);
            } catch (Throwable $prefError) {
                error_log('[Signup Preferences Skipped] ' . $prefError->getMessage());
            }

            $token = $this->tokenService->issueToken($userId, $email);

            Response::json([
                'message' => 'Account created successfully.',
                'token' => $token,
                'user' => [
                    'id' => $userId,
                    'name' => $name,
                    'email' => $email,
                ],
            ], 201);
        } catch (HttpException $exception) {
            Response::json(['error' => $exception->getMessage()], $exception->statusCode);
        } catch (PDOException $exception) {
            error_log('[Signup DB Error] ' . $exception->getMessage());
            Response::json([
                'error' => 'Database error while creating account.',
            ], 503);
        } catch (Throwable $exception) {
            error_log('[Signup Error] ' . $exception->getMessage());
            Response::json([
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
            $email = is_string($rawEmail) ? strtolower(trim($rawEmail)) : '';
            $rawPassword = $request->body['password'] ?? '';
            $password = is_string($rawPassword) ? $rawPassword : '';

            if (filter_var($email, FILTER_VALIDATE_EMAIL) === false || $password === '') {
                Response::json([
                    'error' => 'Valid email and password are required.',
                ], 422);
                return;
            }

            $pdo = Database::connection();
            $stmt = $pdo->prepare(
                'SELECT id, name, email, password_hash FROM users WHERE email = :email LIMIT 1'
            );
            $stmt->execute([':email' => $email]);
            $user = $stmt->fetch();

            if (
                !is_array($user) ||
                !isset($user['password_hash']) ||
                !is_string($user['password_hash']) ||
                !password_verify($password, $user['password_hash'])
            ) {
                Response::json([
                    'error' => 'Invalid email or password.',
                ], 401);
                return;
            }

            $userId = (int) $user['id'];
            $token = $this->tokenService->issueToken($userId, (string) $user['email']);

            Response::json([
                'message' => 'Signed in successfully.',
                'token' => $token,
                'user' => [
                    'id' => $userId,
                    'name' => (string) $user['name'],
                    'email' => (string) $user['email'],
                ],
            ], 200);
        } catch (HttpException $exception) {
            Response::json(['error' => $exception->getMessage()], $exception->statusCode);
        } catch (PDOException $exception) {
            error_log('[Login DB Error] ' . $exception->getMessage());
            Response::json([
                'error' => 'Database connection unavailable during sign in.',
            ], 503);
        } catch (Throwable $exception) {
            error_log('[Login Error] ' . $exception->getMessage());
            Response::json([
                'error' => 'Unable to sign in right now.',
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
            $email = is_string($rawEmail) ? strtolower(trim($rawEmail)) : '';

            if (filter_var($email, FILTER_VALIDATE_EMAIL) === false) {
                Response::json([
                    'error' => 'Please enter a valid email address.',
                ], 422);
                return;
            }

            // Do not disclose whether an account exists and do not claim email delivery
            // until an SMTP/mail provider is configured.
            Response::json([
                'message' => 'Password reset request recorded. Contact support or configure SMTP delivery to send reset links.',
            ], 200);
        } catch (Throwable $exception) {
            error_log('[Forgot Password Error] ' . $exception->getMessage());
            Response::json([
                'error' => 'Unable to process password reset request.',
            ], 500);
        }
    }
}
