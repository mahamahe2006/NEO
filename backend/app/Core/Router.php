<?php

declare(strict_types=1);

namespace NeoAi\Core;

/**
 * Lightweight HTTP router matching method + path to controller handlers.
 */
final class Router
{
    /** @var array<string, array<string, callable(Request): void>> */
    private array $routes = [];

    /**
     * Registers a GET route handler.
     *
     * @param callable(Request): void $handler
     */
    public function get(string $path, callable $handler): void
    {
        $this->add('GET', $path, $handler);
    }

    /**
     * Registers a POST route handler.
     *
     * @param callable(Request): void $handler
     */
    public function post(string $path, callable $handler): void
    {
        $this->add('POST', $path, $handler);
    }

    /**
     * Registers a PATCH route handler.
     *
     * @param callable(Request): void $handler
     */
    public function patch(string $path, callable $handler): void
    {
        $this->add('PATCH', $path, $handler);
    }

    /**
     * Registers a DELETE route handler.
     *
     * @param callable(Request): void $handler
     */
    public function delete(string $path, callable $handler): void
    {
        $this->add('DELETE', $path, $handler);
    }

    /**
     * Registers a route for a specific HTTP method.
     *
     * @param callable(Request): void $handler
     */
    public function add(string $method, string $path, callable $handler): void
    {
        $normalizedMethod = strtoupper($method);
        $normalizedPath = Request::normalizePath($path);
        $this->routes[$normalizedMethod][$normalizedPath] = $handler;
    }

    /**
     * Dispatches the incoming Request or returns a 404 JSON response.
     */
    public function dispatch(Request $request): void
    {
        $methodRoutes = $this->routes[$request->method] ?? [];
        $exactHandler = $methodRoutes[$request->path] ?? null;

        if ($exactHandler !== null) {
            $exactHandler($request);
            return;
        }

        foreach ($methodRoutes as $patternPath => $handler) {
            if (!str_contains($patternPath, '{')) {
                continue;
            }
            $regex = '#^' . preg_replace('/\{([a-zA-Z_][a-zA-Z0-9_]*)\}/', '(?P<$1>[^/]+)', $patternPath) . '$#';
            if ($regex !== null && preg_match($regex, $request->path, $matches) === 1) {
                $params = [];
                foreach ($matches as $key => $value) {
                    if (is_string($key)) {
                        $params[$key] = urldecode($value);
                    }
                }
                $handler($request->withParams($params));
                return;
            }
        }

        Response::json(['error' => 'Route not found'], 404);
    }
}
