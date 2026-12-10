<?php

declare(strict_types=1);

use NeoAi\Controllers\ChatController;
use NeoAi\Controllers\HealthController;
use NeoAi\Core\Router;

return static function (Router $router): void {
    $healthController = new HealthController();
    $chatController = new ChatController();

    $router->get('/', [$healthController, 'getRoot']);
    $router->get('/api/health', [$healthController, 'getHealth']);
    $router->get('/api/topics', [$chatController, 'getTopics']);
    $router->post('/api/chat', [$chatController, 'sendMessage']);
};
