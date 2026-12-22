<?php

declare(strict_types=1);

namespace NeoAi\Core;

use NeoAi\Config\CaBundle;

/**
 * Shared outbound HTTP client supporting native php-curl, OpenSSL streams,
 * and a safe built-in Windows curl.exe fallback when extensions are disabled.
 */
final class HttpClient
{
    /**
     * @param string|array<string, string>|null $body
     * @param array<int, string> $headers
     * @return array{statusCode: int, body: string, error: string, timedOut: bool}
     */
    public static function request(
        string $method,
        string $url,
        string|array|null $body = null,
        array $headers = [],
        int $connectTimeout = 6,
        int $timeout = 30
    ): array {
        $upperMethod = strtoupper(trim($method));

        if (function_exists('curl_init')) {
            return self::viaPhpCurl($upperMethod, $url, $body, $headers, $connectTimeout, $timeout);
        }

        if (self::canUseSystemCurlBinary()) {
            return self::viaSystemCurl($upperMethod, $url, $body, $headers, $connectTimeout, $timeout);
        }

        return [
            'statusCode' => 0,
            'body' => '',
            'error' => 'No HTTPS client available (enable php_curl or ensure curl.exe is present).',
            'timedOut' => false,
        ];
    }

    /**
     * @param string|array<string, string>|null $body
     * @param array<int, string> $headers
     * @return array{statusCode: int, body: string, error: string, timedOut: bool}
     */
    private static function viaPhpCurl(
        string $method,
        string $url,
        string|array|null $body,
        array $headers,
        int $connectTimeout,
        int $timeout
    ): array {
        $ch = curl_init($url);
        if ($ch === false) {
            return [
                'statusCode' => 0,
                'body' => '',
                'error' => 'Unable to initialize HTTP client.',
                'timedOut' => false,
            ];
        }

        $opts = [
            CURLOPT_HTTP_VERSION => CURL_HTTP_VERSION_1_1,
            CURLOPT_HTTPHEADER => $headers,
            CURLOPT_RETURNTRANSFER => true,
            CURLOPT_CONNECTTIMEOUT => $connectTimeout,
            CURLOPT_TIMEOUT => $timeout,
        ];
        if ($method === 'POST') {
            $opts[CURLOPT_POST] = true;
            $opts[CURLOPT_POSTFIELDS] = $body ?? '';
        } elseif ($method !== 'GET') {
            $opts[CURLOPT_CUSTOMREQUEST] = $method;
            if ($body !== null) {
                $opts[CURLOPT_POSTFIELDS] = $body;
            }
        }

        curl_setopt_array($ch, $opts);
        CaBundle::applyCurlSslOptions($ch);

        $rawResponse = curl_exec($ch);
        $curlErrno = curl_errno($ch);
        $curlError = curl_error($ch);
        $statusCode = (int) curl_getinfo($ch, CURLINFO_HTTP_CODE);
        curl_close($ch);

        if ($rawResponse === false || $curlErrno !== 0) {
            return [
                'statusCode' => $statusCode,
                'body' => '',
                'error' => $curlError !== '' ? $curlError : 'Connection failed',
                'timedOut' => $curlErrno === CURLE_OPERATION_TIMEDOUT,
            ];
        }

        return [
            'statusCode' => $statusCode,
            'body' => (string) $rawResponse,
            'error' => '',
            'timedOut' => false,
        ];
    }

    private static function canUseSystemCurlBinary(): bool
    {
        if (!function_exists('proc_open')) {
            return false;
        }
        if (DIRECTORY_SEPARATOR === '\\') {
            return is_file('C:\\Windows\\System32\\curl.exe');
        }
        return is_file('/usr/bin/curl');
    }

    /**
     * @param string|array<string, string>|null $body
     * @param array<int, string> $headers
     * @return array{statusCode: int, body: string, error: string, timedOut: bool}
     */
    private static function viaSystemCurl(
        string $method,
        string $url,
        string|array|null $body,
        array $headers,
        int $connectTimeout,
        int $timeout
    ): array {
        $binary = DIRECTORY_SEPARATOR === '\\'
            ? 'C:\\Windows\\System32\\curl.exe'
            : '/usr/bin/curl';

        $marker = "\n__NEO_HTTP_CODE__:";
        $args = [
            $binary,
            '--silent',
            '--show-error',
            '--http1.1',
            '--connect-timeout',
            (string) max(1, $connectTimeout),
            '--max-time',
            (string) max(1, $timeout),
            '--write-out',
            "{$marker}%{http_code}",
        ];

        $caPath = CaBundle::resolvePath();
        if ($caPath !== null) {
            $args[] = '--cacert';
            $args[] = $caPath;
        }

        if ($method !== 'GET') {
            $args[] = '-X';
            $args[] = $method;
        }

        foreach ($headers as $headerLine) {
            $args[] = '-H';
            $args[] = $headerLine;
        }

        $tempBodyFile = null;
        if (is_string($body)) {
            $tmp = tempnam(sys_get_temp_dir(), 'neo_http_');
            if ($tmp === false) {
                return [
                    'statusCode' => 0,
                    'body' => '',
                    'error' => 'Unable to prepare temporary HTTP payload.',
                    'timedOut' => false,
                ];
            }
            $tempBodyFile = $tmp;
            file_put_contents($tempBodyFile, $body);
            $args[] = '--data-binary';
            $args[] = '@' . $tempBodyFile;
        } elseif (is_array($body)) {
            foreach ($body as $key => $val) {
                $args[] = '--form-string';
                $args[] = "{$key}={$val}";
            }
        }

        $args[] = $url;

        try {
            $descriptors = [
                0 => ['pipe', 'r'],
                1 => ['pipe', 'w'],
                2 => ['pipe', 'w'],
            ];
            $process = @proc_open($args, $descriptors, $pipes);
            if (!is_resource($process)) {
                return [
                    'statusCode' => 0,
                    'body' => '',
                    'error' => 'Unable to launch curl process.',
                    'timedOut' => false,
                ];
            }

            fclose($pipes[0]);
            $stdout = stream_get_contents($pipes[1]) ?: '';
            $stderr = trim(stream_get_contents($pipes[2]) ?: '');
            fclose($pipes[1]);
            fclose($pipes[2]);
            $exitCode = proc_close($process);

            $pos = strrpos($stdout, $marker);
            $statusCode = 0;
            $responseBody = $stdout;
            if ($pos !== false) {
                $codeStr = trim(substr($stdout, $pos + strlen($marker)));
                $statusCode = ctype_digit($codeStr) ? (int) $codeStr : 0;
                $responseBody = substr($stdout, 0, $pos);
            }

            if ($exitCode !== 0) {
                return [
                    'statusCode' => $statusCode,
                    'body' => '',
                    'error' => $stderr !== '' ? $stderr : "curl exited with code {$exitCode}",
                    'timedOut' => $exitCode === 28,
                ];
            }

            return [
                'statusCode' => $statusCode,
                'body' => $responseBody,
                'error' => '',
                'timedOut' => false,
            ];
        } finally {
            if ($tempBodyFile !== null && is_file($tempBodyFile)) {
                @unlink($tempBodyFile);
            }
        }
    }
}
