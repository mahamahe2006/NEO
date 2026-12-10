<?php

declare(strict_types=1);

namespace NeoAi\Core;

use RuntimeException;

/**
 * Exception thrown when an incoming HTTP request fails validation or payload limits.
 */
final class HttpException extends RuntimeException
{
    public function __construct(
        string $message,
        public readonly int $statusCode
    ) {
        parent::__construct($message, $statusCode);
    }
}
