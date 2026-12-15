<?php

declare(strict_types=1);

namespace NeoAi\Config;

use CurlHandle;

/**
 * Resolves a valid Mozilla CA bundle for Windows PHP HTTPS requests (cURL and stream contexts)
 * and validates allowlisted public AI inference tunnel URLs.
 */
final class CaBundle
{
    /**
     * Returns the first readable cacert.pem path from explicit overrides, backend storage,
     * php.ini settings, or standard Windows PHP locations.
     */
    public static function resolvePath(): ?string
    {
        $backendRoot = dirname(__DIR__, 2);
        $candidates = [
            Env::get('AI_CA_BUNDLE', ''),
            Env::get('CURL_CA_BUNDLE', ''),
            Env::get('SSL_CERT_FILE', ''),
            $backendRoot . DIRECTORY_SEPARATOR . 'storage' . DIRECTORY_SEPARATOR . 'certs' . DIRECTORY_SEPARATOR . 'cacert.pem',
            (string) ini_get('curl.cainfo'),
            (string) ini_get('openssl.cafile'),
            'C:/php/extras/ssl/cacert.pem',
        ];

        foreach ($candidates as $candidate) {
            $path = trim((string) $candidate);
            if ($path !== '' && is_file($path) && is_readable($path)) {
                return $path;
            }
        }

        return null;
    }

    /**
     * Applies strict TLS verification and CURLOPT_CAINFO to an initialized cURL handle.
     */
    public static function applyCurlSslOptions(CurlHandle $ch): void
    {
        curl_setopt($ch, CURLOPT_SSL_VERIFYPEER, true);
        curl_setopt($ch, CURLOPT_SSL_VERIFYHOST, 2);

        $caPath = self::resolvePath();
        if ($caPath !== null) {
            curl_setopt($ch, CURLOPT_CAINFO, $caPath);
        }
    }

    /**
     * Returns stream_context_create() SSL options with cafile configured.
     *
     * @return array<string, array<string, mixed>>
     */
    public static function streamSslContextOptions(): array
    {
        $ssl = [
            'verify_peer' => true,
            'verify_peer_name' => true,
        ];

        $caPath = self::resolvePath();
        if ($caPath !== null) {
            $ssl['cafile'] = $caPath;
        }

        return ['ssl' => $ssl];
    }

    /**
     * Validates that a URL points to an allowed HTTPS tunnel (*.trycloudflare.com, *.loca.lt, ngrok)
     * or localhost/127.0.0.1 for local inference.
     */
    public static function isAllowedTunnelUrl(string $url): bool
    {
        $cleanUrl = rtrim(trim($url), '/');
        if ($cleanUrl === '' || filter_var($cleanUrl, FILTER_VALIDATE_URL) === false) {
            return false;
        }

        $parsed = parse_url($cleanUrl);
        if (!is_array($parsed)) {
            return false;
        }

        $scheme = strtolower((string) ($parsed['scheme'] ?? ''));
        $host = strtolower((string) ($parsed['host'] ?? ''));

        $isPublicTunnel = $scheme === 'https' && (
            str_ends_with($host, '.trycloudflare.com') ||
            str_ends_with($host, '.loca.lt') ||
            str_ends_with($host, '.ngrok-free.app') ||
            str_ends_with($host, '.ngrok.io')
        );
        $isLocal = in_array($scheme, ['http', 'https'], true)
            && in_array($host, ['localhost', '127.0.0.1'], true);

        return $isPublicTunnel || $isLocal;
    }
}
