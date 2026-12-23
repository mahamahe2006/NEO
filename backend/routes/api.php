<?php

declare(strict_types=1);

use NeoAi\Controllers\AgentController;
use NeoAi\Controllers\AuthController;
use NeoAi\Controllers\ChatController;
use NeoAi\Controllers\ConversationController;
use NeoAi\Controllers\HealthController;
use NeoAi\Controllers\HealthScheduleController;
use NeoAi\Controllers\ProfileController;
use NeoAi\Core\Router;

return static function (Router $router): void {
    $healthController = new HealthController();
    $healthScheduleController = new HealthScheduleController();
    $authController = new AuthController();
    $chatController = new ChatController();
    $agentController = new AgentController();
    $conversationController = new ConversationController();
    $profileController = new ProfileController();

    $router->get('/', [$healthController, 'getRoot']);
    $router->get('/api/health', [$healthController, 'getHealth']);

    $router->post('/api/auth/signup', [$authController, 'signup']);
    $router->post('/api/auth/login', [$authController, 'login']);
    $router->post('/api/auth/refresh', [$authController, 'refresh']);
    $router->post('/api/auth/logout', [$authController, 'logout']);
    $router->get('/api/auth/me', [$authController, 'me']);
    $router->post('/api/auth/forgot-password', [$authController, 'forgotPassword']);

    $router->get('/api/profile', [$profileController, 'show']);
    $router->post('/api/profile', [$profileController, 'update']);
    $router->patch('/api/profile', [$profileController, 'update']);
    $router->add('PUT', '/api/profile', [$profileController, 'update']);
    $router->post('/api/profile/memories', [$profileController, 'addMemory']);
    $router->delete('/api/profile/memories/{id}', [$profileController, 'deleteMemory']);

    $router->get('/api/conversations', [$conversationController, 'index']);
    $router->post('/api/conversations', [$conversationController, 'create']);
    $router->get('/api/conversations/{id}', [$conversationController, 'show']);
    $router->patch('/api/conversations/{id}', [$conversationController, 'rename']);
    $router->delete('/api/conversations/{id}', [$conversationController, 'destroy']);

    $router->get('/api/topics', [$chatController, 'getTopics']);
    $router->get('/api/chat/history', [$chatController, 'getHistory']);
    $router->post('/api/chat', [$chatController, 'sendMessage']);
    $router->post('/api/chat/stream', [$chatController, 'streamMessage']);
    $router->post('/api/chat/file', [$chatController, 'uploadChatFile']);

    $router->post('/api/agent/turn', [$agentController, 'processTurn']);
    $router->get('/api/actions', [$agentController, 'listActions']);
    $router->post('/api/actions/status', [$agentController, 'updateActionStatus']);
    $router->post('/api/ai/tunnel', [$agentController, 'updateAiTunnel']);

    $router->get('/api/health-schedules', [$healthScheduleController, 'index']);
    $router->post('/api/health-schedules', [$healthScheduleController, 'create']);
    $router->patch('/api/health-schedules/{id}', [$healthScheduleController, 'update']);
    $router->add('PUT', '/api/health-schedules/{id}', [$healthScheduleController, 'update']);
    $router->patch('/api/health-schedules/{id}/toggle', [$healthScheduleController, 'toggle']);
    $router->delete('/api/health-schedules/{id}', [$healthScheduleController, 'destroy']);
};
