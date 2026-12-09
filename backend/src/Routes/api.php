<?php

declare(strict_types=1);

use NeoAi\Controllers\HealthController;
use NeoAi\Core\Router;

return static function (Router $router): void {
    $healthController = new HealthController();

    $router->get('/', [$healthController, 'getRoot']);
    $router->get('/api/health', [$healthController, 'getHealth']);
};
