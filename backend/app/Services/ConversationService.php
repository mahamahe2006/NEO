<?php

declare(strict_types=1);

namespace NeoAi\Services;

use NeoAi\Config\Database;
use NeoAi\Core\HttpException;
use PDO;
use Throwable;

/**
 * Manages authenticated user conversation threads and persisted messages in MySQL.
 */
final class ConversationService
{
    /**
     * Lists all conversations owned by the given user ordered most-recent first.
     *
     * @return array<int, array{id: int, title: string, created_at: string, updated_at: string}>
     */
    public function listForUser(int $userId): array
    {
        $pdo = $this->requireDatabase();
        $stmt = $pdo->prepare(
            'SELECT id, title, created_at, updated_at
             FROM conversations
             WHERE user_id = :user_id
             ORDER BY updated_at DESC, id DESC'
        );
        $stmt->execute(['user_id' => $userId]);
        $rows = $stmt->fetchAll();

        $result = [];
        foreach ($rows as $row) {
            $result[] = $this->formatConversationRow($row);
        }
        return $result;
    }

    /**
     * Fetches a single owned conversation along with its chronological messages.
     *
     * @return array{
     *   conversation: array{id: int, title: string, created_at: string, updated_at: string},
     *   messages: array<int, array{id: int, role: string, content: string, created_at: string}>
     * }
     * @throws HttpException When conversation does not exist or belongs to another user.
     */
    public function getForUser(int $userId, int $conversationId): array
    {
        $pdo = $this->requireDatabase();
        $row = $this->findOwnedConversation($pdo, $userId, $conversationId);

        $msgStmt = $pdo->prepare(
            "SELECT id, role, content, created_at
             FROM messages
             WHERE conversation_id = :cid AND role IN ('user', 'assistant')
             ORDER BY created_at ASC, id ASC"
        );
        $msgStmt->execute(['cid' => $conversationId]);
        $msgRows = $msgStmt->fetchAll();

        $messages = [];
        foreach ($msgRows as $msg) {
            $messages[] = [
                'id' => (int) $msg['id'],
                'role' => (string) $msg['role'],
                'content' => (string) $msg['content'],
                'created_at' => $this->toIsoUtc((string) $msg['created_at']),
            ];
        }

        return [
            'conversation' => $this->formatConversationRow($row),
            'messages' => $messages,
        ];
    }

    /**
     * Creates a new empty conversation owned by the user.
     *
     * @return array{id: int, title: string, created_at: string, updated_at: string}
     */
    public function createForUser(int $userId, string $rawTitle = 'New Chat'): array
    {
        $pdo = $this->requireDatabase();
        $title = $this->normalizeTitle($rawTitle);

        $stmt = $pdo->prepare(
            'INSERT INTO conversations (user_id, title) VALUES (:user_id, :title)'
        );
        $stmt->execute([
            'user_id' => $userId,
            'title' => $title,
        ]);

        $id = (int) $pdo->lastInsertId();
        $row = $this->findOwnedConversation($pdo, $userId, $id);
        return $this->formatConversationRow($row);
    }

    /**
     * Renames an owned conversation.
     *
     * @return array{id: int, title: string, created_at: string, updated_at: string}
     */
    public function renameForUser(int $userId, int $conversationId, string $rawTitle): array
    {
        $title = $this->normalizeTitle($rawTitle, allowDefault: false);
        $pdo = $this->requireDatabase();
        $this->findOwnedConversation($pdo, $userId, $conversationId);

        $stmt = $pdo->prepare(
            'UPDATE conversations SET title = :title WHERE id = :id AND user_id = :user_id'
        );
        $stmt->execute([
            'title' => $title,
            'id' => $conversationId,
            'user_id' => $userId,
        ]);

        $updated = $this->findOwnedConversation($pdo, $userId, $conversationId);
        return $this->formatConversationRow($updated);
    }

    /**
     * Deletes an owned conversation (messages cascade via FK).
     */
    public function deleteForUser(int $userId, int $conversationId): void
    {
        $pdo = $this->requireDatabase();
        $this->findOwnedConversation($pdo, $userId, $conversationId);

        $stmt = $pdo->prepare('DELETE FROM conversations WHERE id = :id AND user_id = :user_id');
        $stmt->execute([
            'id' => $conversationId,
            'user_id' => $userId,
        ]);
    }

    /**
     * Persists a user+assistant exchange, auto-creating the conversation on first message.
     *
     * @return array{id: int, title: string, created_at: string, updated_at: string}
     */
    public function appendExchange(
        int $userId,
        ?int $conversationId,
        string $userMessage,
        string $aiReply
    ): array {
        $pdo = $this->requireDatabase();
        for ($attempt = 0; $attempt < 2; $attempt++) {
            try {
                return $this->performAppendExchange(
                    $pdo,
                    $userId,
                    $conversationId,
                    $userMessage,
                    $aiReply
                );
            } catch (Throwable $exception) {
                $msg = $exception->getMessage();
                $isGoneAway = $attempt === 0 && (
                    str_contains($msg, '2006') ||
                    str_contains(strtolower($msg), 'gone away') ||
                    str_contains(strtolower($msg), 'lost connection')
                );
                if ($isGoneAway) {
                    $pdo = Database::reconnect();
                    continue;
                }
                throw $exception;
            }
        }
        throw new HttpException('Unable to save conversation exchange.', 503);
    }

    /**
     * @return array{id: int, title: string, created_at: string, updated_at: string}
     */
    private function performAppendExchange(
        PDO $pdo,
        int $userId,
        ?int $conversationId,
        string $userMessage,
        string $aiReply
    ): array {
        $pdo->beginTransaction();

        try {
            if ($conversationId === null || $conversationId <= 0) {
                $title = $this->deriveTitleFromPrompt($userMessage);
                $create = $pdo->prepare(
                    'INSERT INTO conversations (user_id, title) VALUES (:user_id, :title)'
                );
                $create->execute([
                    'user_id' => $userId,
                    'title' => $title,
                ]);
                $conversationId = (int) $pdo->lastInsertId();
            } else {
                $this->findOwnedConversation($pdo, $userId, $conversationId);
            }

            $insertMsg = $pdo->prepare(
                'INSERT INTO messages (conversation_id, role, content) VALUES (:cid, :role, :content)'
            );
            $insertMsg->execute([
                'cid' => $conversationId,
                'role' => 'user',
                'content' => $userMessage,
            ]);
            $insertMsg->execute([
                'cid' => $conversationId,
                'role' => 'assistant',
                'content' => $aiReply,
            ]);

            $touch = $pdo->prepare(
                'UPDATE conversations SET updated_at = CURRENT_TIMESTAMP WHERE id = :id AND user_id = :user_id'
            );
            $touch->execute([
                'id' => $conversationId,
                'user_id' => $userId,
            ]);

            $pdo->commit();
        } catch (Throwable $exception) {
            if ($pdo->inTransaction()) {
                $pdo->rollBack();
            }
            throw $exception;
        }

        $row = $this->findOwnedConversation($pdo, $userId, $conversationId);
        return $this->formatConversationRow($row);
    }

    public function deriveTitleFromPrompt(string $prompt): string
    {
        $clean = trim(preg_replace('/\s+/', ' ', $prompt) ?? '');
        if ($clean === '') {
            return 'New Chat';
        }
        $len = function_exists('mb_strlen')
            ? mb_strlen($clean, 'UTF-8')
            : (int) preg_match_all('/./u', $clean);
        if ($len <= 48) {
            return $clean;
        }
        $slice = function_exists('mb_substr')
            ? mb_substr($clean, 0, 45, 'UTF-8')
            : substr($clean, 0, 45);
        return rtrim($slice) . '...';
    }

    private function normalizeTitle(string $rawTitle, bool $allowDefault = true): string
    {
        $clean = trim(preg_replace('/\s+/', ' ', $rawTitle) ?? '');
        if ($clean === '') {
            if ($allowDefault) {
                return 'New Chat';
            }
            throw new HttpException('Conversation title is required.', 422);
        }
        $len = function_exists('mb_strlen')
            ? mb_strlen($clean, 'UTF-8')
            : (int) preg_match_all('/./u', $clean);
        if ($len > 255) {
            throw new HttpException('Conversation title cannot exceed 255 characters.', 422);
        }
        return $clean;
    }

    /**
     * @return array<string, mixed>
     */
    private function findOwnedConversation(PDO $pdo, int $userId, int $conversationId): array
    {
        if ($conversationId <= 0) {
            throw new HttpException('Conversation not found.', 404);
        }
        $stmt = $pdo->prepare(
            'SELECT id, title, created_at, updated_at
             FROM conversations
             WHERE id = :id AND user_id = :user_id
             LIMIT 1'
        );
        $stmt->execute([
            'id' => $conversationId,
            'user_id' => $userId,
        ]);
        $row = $stmt->fetch();
        if (!is_array($row)) {
            throw new HttpException('Conversation not found.', 404);
        }
        return $row;
    }

    /**
     * @param array<string, mixed> $row
     * @return array{id: int, title: string, created_at: string, updated_at: string}
     */
    private function formatConversationRow(array $row): array
    {
        return [
            'id' => (int) $row['id'],
            'title' => (string) $row['title'],
            'created_at' => $this->toIsoUtc((string) $row['created_at']),
            'updated_at' => $this->toIsoUtc((string) $row['updated_at']),
        ];
    }

    private function toIsoUtc(string $mysqlTimestamp): string
    {
        $ts = strtotime($mysqlTimestamp);
        if ($ts === false) {
            return $mysqlTimestamp;
        }
        return gmdate('Y-m-d\TH:i:s\Z', $ts);
    }

    private function requireDatabase(): PDO
    {
        try {
            return Database::connection();
        } catch (Throwable $exception) {
            error_log('[Conversation DB Error] ' . $exception->getMessage());
            throw new HttpException('Conversation database is currently unavailable.', 503);
        }
    }
}
