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

    /**
     * Verifies a Bearer JWT token and returns its claims, or null if invalid/expired.
     *
     * @return array{user_id: int, email: string}|null
     */
    public function verifyToken(string $token): ?array
    {
        $secret = trim(Env::get('JWT_SECRET', ''));
        if ($secret === '' || $secret === 'replace_with_a_secure_random_secret') {
            return null;
        }

        $parts = explode('.', trim($token));
        if (count($parts) !== 3) {
            return null;
        }

        [$encodedHeader, $encodedPayload, $encodedSignature] = $parts;
        $signingInput = $encodedHeader . '.' . $encodedPayload;
        $expectedSig = self::base64UrlEncode(hash_hmac('sha256', $signingInput, $secret, true));

        if (!hash_equals($expectedSig, $encodedSignature)) {
            return null;
        }

        $payloadJson = self::base64UrlDecode($encodedPayload);
        if ($payloadJson === null) {
            return null;
        }

        try {
            $payload = json_decode($payloadJson, true, 512, JSON_THROW_ON_ERROR);
        } catch (JsonException) {
            return null;
        }

        if (!is_array($payload) || !isset($payload['sub'], $payload['exp'])) {
            return null;
        }

        if (!is_numeric($payload['exp']) || (int) $payload['exp'] < time()) {
            return null;
        }

        $userId = is_numeric($payload['sub']) ? (int) $payload['sub'] : 0;
        if ($userId <= 0) {
            return null;
        }

        return [
            'user_id' => $userId,
            'email' => isset($payload['email']) && is_string($payload['email']) ? $payload['email'] : '',
        ];
    }

    /**
     * Extracts a verified user_id from the current PHP request Authorization header.
     */
    public function extractUserIdFromGlobals(): ?int
    {
        $header = $_SERVER['HTTP_AUTHORIZATION'] ?? $_SERVER['REDIRECT_HTTP_AUTHORIZATION'] ?? null;
        if (!is_string($header) && function_exists('getallheaders')) {
            $headers = getallheaders();
            if (is_array($headers)) {
                foreach ($headers as $key => $val) {
                    if (is_string($key) && strcasecmp($key, 'Authorization') === 0 && is_string($val)) {
                        $header = $val;
                        break;
                    }
                }
            }
        }

        return $this->extractUserIdFromHeader(is_string($header) ? $header : null);
    }

    /**
     * Extracts a verified user_id from an Authorization: Bearer <token> header.
     */
    public function extractUserIdFromHeader(?string $authorizationHeader): ?int
    {
        if ($authorizationHeader === null) {
            return null;
        }
        if (!preg_match('/^\s*Bearer\s+(.+)$/i', $authorizationHeader, $matches)) {
            return null;
        }
        $claims = $this->verifyToken($matches[1]);
        return $claims !== null ? $claims['user_id'] : null;
    }

    private static function base64UrlEncode(string $raw): string
    {
        return rtrim(strtr(base64_encode($raw), '+/', '-_'), '=');
    }

    private static function base64UrlDecode(string $encoded): ?string
    {
        $remainder = strlen($encoded) % 4;
        if ($remainder > 0) {
            $encoded .= str_repeat('=', 4 - $remainder);
        }
        $decoded = base64_decode(strtr($encoded, '-_', '+/'), true);
        return $decoded === false ? null : $decoded;
    }
}
