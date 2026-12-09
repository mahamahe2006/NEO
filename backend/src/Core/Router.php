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
        $handler = $this->routes[$request->method][$request->path] ?? null;

        if ($handler === null) {
            Response::json(['error' => 'Route not found'], 404);
            return;
        }

        $handler($request);
    }
}
