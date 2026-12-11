<?php

declare(strict_types=1);

use NeoAi\Controllers\AuthController;
use NeoAi\Controllers\ChatController;
use NeoAi\Controllers\HealthController;
use NeoAi\Core\Router;

return static function (Router $router): void {
    $healthController = new HealthController();
    $authController = new AuthController();
    $chatController = new ChatController();
    $authController = new AuthController();

    $router->get('/', [$healthController, 'getRoot']);
    $router->get('/api/health', [$healthController, 'getHealth']);

    $router->post('/api/auth/signup', [$authController, 'signup']);
    $router->post('/api/auth/login', [$authController, 'login']);
    $router->post('/api/auth/forgot-password', [$authController, 'forgotPassword']);

    $router->get('/api/topics', [$chatController, 'getTopics']);
    $router->post('/api/chat', [$chatController, 'sendMessage']);

    $router->post('/api/auth/signup', [$authController, 'signup']);
    $router->post('/api/auth/login', [$authController, 'login']);
    $router->get('/api/auth/me', [$authController, 'me']);
    $router->post('/api/auth/forgot-password', [$authController, 'forgotPassword']);
};
