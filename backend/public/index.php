<?php

declare(strict_types=1);

// Prevent raw HTML error output on API endpoints and allow 60s AI inference calls.
ini_set('display_errors', '0');
if (function_exists('set_time_limit')) {
    @set_time_limit(115);
}

use NeoAi\Config\Env;
use NeoAi\Core\HttpException;
use NeoAi\Core\Request;
use NeoAi\Core\Response;
use NeoAi\Core\Router;

// Allow PHP's built-in development server (`php -S`) to serve existing static files if any.
if (PHP_SAPI === 'cli-server') {
    $urlPath = parse_url((string) ($_SERVER['REQUEST_URI'] ?? '/'), PHP_URL_PATH);
    $candidate = is_string($urlPath) ? __DIR__ . $urlPath : '';
    if ($urlPath !== '/' && $candidate !== '' && is_file($candidate)) {
        return false;
    }
}

$backendRoot = dirname(__DIR__);

// Zero-dependency PSR-4 autoloader for the NeoAi\ namespace under backend/app/.
spl_autoload_register(static function (string $class) use ($backendRoot): void {
    $prefix = 'NeoAi\\';
    if (!str_starts_with($class, $prefix)) {
        return;
    }

    $relativeClass = substr($class, strlen($prefix));
    $file = $backendRoot . DIRECTORY_SEPARATOR . 'app' . DIRECTORY_SEPARATOR
        . str_replace('\\', DIRECTORY_SEPARATOR, $relativeClass) . '.php';

    if (is_file($file)) {
        require_once $file;
    }
});

Env::load($backendRoot . DIRECTORY_SEPARATOR . '.env');

// Security and CORS headers.
$corsOrigin = Env::get('CORS_ORIGIN', '*');
header('X-Content-Type-Options: nosniff');
header('X-Frame-Options: DENY');
header('Referrer-Policy: no-referrer');
header("Access-Control-Allow-Origin: {$corsOrigin}");
header('Access-Control-Allow-Methods: GET, POST, PUT, PATCH, DELETE, OPTIONS');
header('Access-Control-Allow-Headers: Content-Type, Authorization');

if (strtoupper((string) ($_SERVER['REQUEST_METHOD'] ?? 'GET')) === 'OPTIONS') {
    http_response_code(204);
    exit;
}

try {
    $router = new Router();
    $registerRoutes = require $backendRoot . DIRECTORY_SEPARATOR . 'routes' . DIRECTORY_SEPARATOR . 'api.php';
    $registerRoutes($router);

    $request = Request::capture();
    $router->dispatch($request);
} catch (HttpException $exception) {
    Response::json(['error' => $exception->getMessage()], $exception->statusCode);
} catch (Throwable $exception) {
    error_log('[Server Error] ' . $exception->getMessage());
    Response::json(['error' => 'Internal server error'], 500);
}
