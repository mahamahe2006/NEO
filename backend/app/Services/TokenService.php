<?php

declare(strict_types=1);

namespace NeoAi\Services;

use JsonException;
use NeoAi\Config\Env;
use NeoAi\Core\HttpException;

/**
 * Signs and verifies HS256 JWT tokens using JWT_SECRET from backend/.env.
 */
final class TokenService
{
    private const DEFAULT_TTL_SECONDS = 604800; // 7 days

    /**
     * Generates a signed HS256 JWT for the authenticated user.
     */
    public function issueToken(int $userId, string $email): string
    {
        $secret = trim(Env::get('JWT_SECRET', ''));
        if ($secret === '' || $secret === 'replace_with_a_secure_random_secret') {
            throw new HttpException('Server JWT_SECRET is not configured.', 500);
        }

        $now = time();
        $header = ['alg' => 'HS256', 'typ' => 'JWT'];
        $payload = [
            'sub' => $userId,
            'email' => $email,
            'iat' => $now,
            'exp' => $now + self::DEFAULT_TTL_SECONDS,
        ];

        try {
            $encodedHeader = self::base64UrlEncode(json_encode($header, JSON_THROW_ON_ERROR));
            $encodedPayload = self::base64UrlEncode(json_encode($payload, JSON_THROW_ON_ERROR));
        } catch (JsonException) {
            throw new HttpException('Failed to encode authentication token.', 500);
        }

        $signingInput = $encodedHeader . '.' . $encodedPayload;
        $signature = hash_hmac('sha256', $signingInput, $secret, true);

        return $signingInput . '.' . self::base64UrlEncode($signature);
    }

    private static function base64UrlEncode(string $raw): string
    {
        return rtrim(strtr(base64_encode($raw), '+/', '-_'), '=');
    }
}
