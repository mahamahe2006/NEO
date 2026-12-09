<?php

declare(strict_types=1);

namespace NeoAi\Controllers;

use NeoAi\Config\Database;
use NeoAi\Core\Request;
use NeoAi\Core\Response;
use Throwable;

/**
 * Handles service status and MySQL health check endpoints.
 */
final class HealthController
{
    /**
     * Basic root endpoint confirming the PHP backend server is reachable.
     */
    public function getRoot(Request $request): void
    {
        Response::json([
            'service' => 'NEO AI Backend',
            'status' => 'running',
        ], 200);
    }

    /**
     * Health check endpoint verifying PHP responsiveness and MySQL connectivity.
     */
    public function getHealth(Request $request): void
    {
        try {
            Database::checkConnection();
            Response::json([
                'server' => 'healthy',
                'database' => 'connected',
            ], 200);
        } catch (Throwable $error) {
            $reason = $error->getMessage() !== '' ? $error->getMessage() : 'Connection failed';
            error_log("[Health Check] Database check failed ({$reason})");

            Response::json([
                'server' => 'healthy',
                'database' => 'disconnected',
                'error' => 'Database connection unavailable',
            ], 503);
        }
    }
}
