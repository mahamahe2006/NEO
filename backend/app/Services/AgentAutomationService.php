<?php

declare(strict_types=1);

namespace NeoAi\Services;

use JsonException;
use NeoAi\Config\Database;
use NeoAi\Config\Env;
use NeoAi\Core\HttpException;
use PDO;
use Throwable;

/**
 * Parses allowlisted Siri/Alexa voice & chat automation intents (English, Tamil, Tanglish),
 * persists tasks/actions to MySQL `agent_actions`, and executes approved backend webhooks safely.
 */
final class AgentAutomationService
{
    /** @var array<string, array{title: string, url: string}> */
    private const KNOWN_APP_URLS = [
        'chrome' => ['title' => 'Open Chrome', 'url' => 'https://www.google.com'],
        'google chrome' => ['title' => 'Open Chrome', 'url' => 'https://www.google.com'],
        'browser' => ['title' => 'Open Browser', 'url' => 'https://www.google.com'],
        'new tab' => ['title' => 'Open New Tab', 'url' => 'https://www.google.com'],
        'youtube' => ['title' => 'Open YouTube', 'url' => 'https://www.youtube.com'],
        'google' => ['title' => 'Open Google', 'url' => 'https://www.google.com'],
        'maps' => ['title' => 'Open Google Maps', 'url' => 'https://maps.google.com'],
        'google maps' => ['title' => 'Open Google Maps', 'url' => 'https://maps.google.com'],
        'gmail' => ['title' => 'Open Gmail', 'url' => 'https://mail.google.com'],
        'mail' => ['title' => 'Open Gmail', 'url' => 'https://mail.google.com'],
        'whatsapp' => ['title' => 'Open WhatsApp', 'url' => 'https://web.whatsapp.com'],
        'instagram' => ['title' => 'Open Instagram', 'url' => 'https://www.instagram.com'],
        'github' => ['title' => 'Open GitHub', 'url' => 'https://github.com'],
        'calendar' => ['title' => 'Open Google Calendar', 'url' => 'https://calendar.google.com'],
        'spotify' => ['title' => 'Open Spotify', 'url' => 'https://open.spotify.com'],
        'chatgpt' => ['title' => 'Open ChatGPT', 'url' => 'https://chatgpt.com'],
        'kaggle' => ['title' => 'Open Kaggle', 'url' => 'https://www.kaggle.com'],
        'amazon' => ['title' => 'Open Amazon', 'url' => 'https://www.amazon.in'],
        'flipkart' => ['title' => 'Open Flipkart', 'url' => 'https://www.flipkart.com'],
        'wikipedia' => ['title' => 'Open Wikipedia', 'url' => 'https://www.wikipedia.org'],
        'linkedin' => ['title' => 'Open LinkedIn', 'url' => 'https://www.linkedin.com'],
        'netflix' => ['title' => 'Open Netflix', 'url' => 'https://www.netflix.com'],
        'twitter' => ['title' => 'Open X', 'url' => 'https://x.com'],
        'x' => ['title' => 'Open X', 'url' => 'https://x.com'],
        'facebook' => ['title' => 'Open Facebook', 'url' => 'https://www.facebook.com'],
        'reddit' => ['title' => 'Open Reddit', 'url' => 'https://www.reddit.com'],
        'drive' => ['title' => 'Open Google Drive', 'url' => 'https://drive.google.com'],
        'google drive' => ['title' => 'Open Google Drive', 'url' => 'https://drive.google.com'],
        'docs' => ['title' => 'Open Google Docs', 'url' => 'https://docs.google.com'],
        'meet' => ['title' => 'Open Google Meet', 'url' => 'https://meet.google.com'],
        'telegram' => ['title' => 'Open Telegram', 'url' => 'https://web.telegram.org'],
        'canva' => ['title' => 'Open Canva', 'url' => 'https://www.canva.com'],
        'gemini' => ['title' => 'Open Gemini', 'url' => 'https://gemini.google.com'],
    ];

    /** @var array<int, string> */
    private const IGNORED_STOPWORDS = [
        'to', 'the', 'a', 'an', 'for', 'me', 'my', 'it', 'this', 'that', 'on', 'in', 'at', 'by', 'of',
    ];

    /**
     * Normalizes optional chat history to the last 12 valid user/assistant turns.
     *
     * @return array<int, array{role: string, content: string}>
     */
    public function normalizeHistory(mixed $rawHistory): array
    {
        if (!is_array($rawHistory)) {
            return [];
        }

        $normalized = [];
        foreach ($rawHistory as $entry) {
            if (!is_array($entry)) {
                continue;
            }
            $role = isset($entry['role']) && is_string($entry['role']) ? trim($entry['role']) : '';
            $content = isset($entry['content']) && is_string($entry['content']) ? trim($entry['content']) : '';
            if (!in_array($role, ['user', 'assistant'], true) || $content === '') {
                continue;
            }
            $normalized[] = [
                'role' => $role,
                'content' => $content,
            ];
        }

        return array_slice($normalized, -12);
    }

    /**
     * Runs a complete voice/chat automation turn: detects allowlisted intents,
     * reads/writes MySQL reminders/actions, calls Qwen3 via AiService, and cleans spoken reply.
     *
     * @param array<int, array{role: string, content: string}> $history
     * @return array<string, mixed>
     */
    public function processConversationTurn(
        AiService $aiService,
        string $message,
        array $history = [],
        string $preferredLang = 'auto',
        ?int $userId = null,
        int $maxNewTokens = 220,
        float $temperature = 0.6
    ): array {
        $action = $this->detectAction($message);
        $recentReminders = [];

        if ($action !== null && $action['name'] === 'list_reminders') {
            $recentReminders = $this->listRecentActions($userId, 8, 'create_reminder');
            $action['payload']['items'] = $recentReminders;
        }

        $effectiveLang = $this->resolveLanguagePreference($message, $preferredLang);
        $promptForModel = $this->buildModelPrompt($message, $action, $recentReminders, $effectiveLang);
        $sessionId = $userId !== null ? 'user_' . $userId : 'default_session';

        try {
            $aiResult = $aiService->generateAgentResult(
                $promptForModel,
                $history,
                $effectiveLang,
                $sessionId,
                $maxNewTokens,
                $temperature,
                $message
            );
        } catch (HttpException $exception) {
            if ($action === null) {
                throw $exception;
            }
            $aiResult = [
                'reply' => $this->buildFallbackReply($action, $recentReminders) . ' (AI tunnel offline — ran tool directly.)',
                'detected_lang' => $effectiveLang,
                'remote_action' => null,
                'requires_approval' => !empty($action['requires_approval']),
                'audio_base64' => null,
            ];
        }

        $replyText = (string) $aiResult['reply'];
        if (preg_match('/\[\[ACTION:\s*(\{.*?\})\s*\]\]/is', $replyText, $tagMatch) === 1) {
            $replyText = trim(preg_replace('/\[\[ACTION:\s*\{.*?\}\s*\]\]/is', '', $replyText) ?? $replyText);
            if ($action === null) {
                $action = $this->buildActionFromModelTag($tagMatch[1]);
            }
        }

        if ($action === null && $aiResult['remote_action'] !== null) {
            $action = $this->normalizeRemoteAction(
                $aiResult['remote_action'],
                $aiResult['requires_approval']
            );
        }

        if ($action === null) {
            $action = $this->inferActionFromAssistantReply($replyText);
        }

        if ($action !== null) {
            $actionId = $this->persistAction($userId, $action);
            if ($actionId !== null) {
                $action['id'] = $actionId;
            }
        }

        $cleanSpoken = $this->toSpokenText($replyText);
        if ($cleanSpoken === '' && $action !== null) {
            $cleanSpoken = $this->buildFallbackReply($action, $recentReminders);
        }

        return [
            'reply' => $cleanSpoken,
            'spoken_reply' => $cleanSpoken,
            'detected_lang' => $effectiveLang === 'en-IN' ? 'en-IN' : $aiResult['detected_lang'],
            'action' => $action,
            'requires_approval' => $action !== null
                ? !empty($action['requires_approval'])
                : $aiResult['requires_approval'],
            'audio_base64' => $aiResult['audio_base64'] ?? null,
        ];
    }

    /**
     * Detects an allowlisted automation action from user speech/text.
     *
     * @return array<string, mixed>|null
     */
    public function detectAction(string $rawMessage): ?array
    {
        $message = $this->normalizeVoiceTranscript($rawMessage);
        if ($message === '') {
            return null;
        }

        $lower = strtolower($message);

        if ($this->matchesAny($message, [
            '/\b(?:schedule|create|add|book)\b.*\b(?:calendar|meeting|event|appointment)\b/i',
            '/\bin\s+calendar\b/i',
            '/\b(?:add|create|write|save)\b.*\b(?:google\s+keep|keep\s+notes?|notes?\s+app)\b/i',
        ])) {
            return $this->buildPhoneAppAutomationAction($message);
        }

        if ($this->matchesAny($message, [
            '/^(?:please\s+)?(?:open|go\s+to|navigate\s+to|switch\s+to|take\s+me\s+to|show)\s+(?:the\s+)?(chat(?:\s+screen)?|voice(?:\s+(?:mode|orb|assistant))?|home(?:\s+screen)?|welcome(?:\s+screen)?|login(?:\s+page)?|sign\s*in|sign\s*up|register|history|saved\s+(?:tasks|actions))$/i',
            '/^(chat|voice|home|login|sign\s*in|sign\s*up|history)\s+(?:open\s+pannu|po|kaatu)$/i',
        ], $m)) {
            $target = strtolower(trim($m[1]));
            $routeInfo = match (true) {
                str_contains($target, 'chat') => ['route' => '/chat', 'title' => 'Open Chat'],
                str_contains($target, 'voice') => ['route' => '/voice', 'title' => 'Open Voice Mode'],
                str_contains($target, 'login') || str_contains($target, 'sign in') => ['route' => '/login', 'title' => 'Open Sign In'],
                str_contains($target, 'sign up') || str_contains($target, 'register') => ['route' => '/signup', 'title' => 'Open Sign Up'],
                str_contains($target, 'history') || str_contains($target, 'saved') => ['route' => 'open_history', 'title' => 'Show Saved Actions'],
                default => ['route' => '/welcome', 'title' => 'Open Home'],
            };

            return [
                'name' => 'navigate_app',
                'title' => $routeInfo['title'],
                'subtitle' => "Navigating to {$routeInfo['title']}",
                'payload' => ['route' => $routeInfo['route'], 'target' => $target],
                'requires_approval' => false,
                'approval_status' => 'approved',
                'execution_status' => 'succeeded',
            ];
        }

        if ($this->matchesAny($message, [
            '/\b(show|list|read|check|what are)\b.*\b(reminders?|alarms?|tasks?|notes?|to-?dos?)\b/i',
            '/\b(en|ennoda|my)\s+(reminders?|tasks?|alarms?|notes?)\b/i',
        ])) {
            return [
                'name' => 'list_reminders',
                'title' => 'My Reminders & Tasks',
                'subtitle' => 'Fetching saved items from NEO database',
                'payload' => ['limit' => 8],
                'requires_approval' => false,
                'approval_status' => 'approved',
                'execution_status' => 'succeeded',
            ];
        }

        if ($this->matchesAny($message, [
            '/^(?:please\s+)?(?:remind\s+me(?:\s+to)?|set\s+(?:a\s+)?(?:reminder|alarm)(?:\s+(?:to|for))?|add\s+(?:a\s+)?task(?:\s+to)?|save\s+(?:a\s+)?note(?:\s+that)?)\s+(.+)$/i',
            '/^(.+?)\s+(?:nyabagam\s+vai|reminder\s+set\s+pannu|alarm\s+vai)$/i',
        ], $m)) {
            $taskText = trim($m[1]);
            return [
                'name' => 'create_reminder',
                'title' => 'Save Reminder',
                'subtitle' => $taskText,
                'payload' => [
                    'task' => $taskText,
                    'source_text' => $message,
                ],
                'requires_approval' => false,
                'approval_status' => 'approved',
                'execution_status' => 'succeeded',
            ];
        }

        if ($this->matchesAny($message, [
            '/^(?:please\s+)?(?:trigger|run|execute|call)\s+(?:the\s+)?(?:webhook|automation|workflow)\s+(.+)$/i',
        ], $m)) {
            $target = trim($m[1]);
            $matchedUrl = $this->resolveAllowlistedWebhook($target);
            return [
                'name' => 'trigger_webhook',
                'title' => 'Trigger Automation Webhook',
                'subtitle' => $matchedUrl !== null
                    ? $matchedUrl
                    : 'Not in AUTOMATION_WEBHOOK_ALLOWLIST',
                'payload' => [
                    'target' => $target,
                    'webhook_url' => $matchedUrl,
                ],
                'requires_approval' => true,
                'approval_status' => 'pending',
                'execution_status' => 'queued',
            ];
        }

        if ($this->matchesAny($message, [
            '/^(?:please\s+)?(?:call|dial|ring)\s+(.+)$/i',
            '/^(.+?)\s+ku\s+call\s+pannu$/i',
        ], $m)) {
            $target = trim($m[1]);
            $digits = preg_replace('/[^\d+]/', '', $target) ?? '';
            return [
                'name' => 'call_phone',
                'title' => 'Phone Call',
                'subtitle' => $digits !== '' ? "Call {$digits}" : "Dial {$target}",
                'payload' => [
                    'recipient' => $target,
                    'phone' => $digits,
                    'url' => $digits !== '' ? "tel:{$digits}" : 'tel:',
                ],
                'requires_approval' => true,
                'approval_status' => 'pending',
                'execution_status' => 'queued',
            ];
        }

        if ($this->matchesAny($message, [
            '/^(?:please\s+)?(?:send\s+(?:an?\s+)?(?:sms|text|message|whatsapp)(?:\s+to)?|whatsapp|sms|text)\s+([^\s]+)(?:\s+(?:saying|that|:|-))?\s*(.*)$/i',
        ], $m)) {
            $recipient = trim($m[1]);
            $bodyText = trim($m[2] ?? '');
            $digits = preg_replace('/[^\d+]/', '', $recipient) ?? '';
            $isWhatsApp = str_contains($lower, 'whatsapp');
            $url = $isWhatsApp
                ? ($digits !== ''
                    ? 'https://wa.me/' . ltrim($digits, '+') . ($bodyText !== '' ? '?text=' . rawurlencode($bodyText) : '')
                    : 'https://web.whatsapp.com')
                : ($digits !== ''
                    ? "sms:{$digits}" . ($bodyText !== '' ? '?body=' . rawurlencode($bodyText) : '')
                    : 'sms:');

            return [
                'name' => 'send_sms',
                'title' => $isWhatsApp ? 'Send WhatsApp Message' : 'Send SMS Message',
                'subtitle' => $bodyText !== '' ? "To {$recipient}: {$bodyText}" : "Message {$recipient}",
                'payload' => [
                    'recipient' => $recipient,
                    'message' => $bodyText,
                    'channel' => $isWhatsApp ? 'whatsapp' : 'sms',
                    'url' => $url,
                ],
                'requires_approval' => true,
                'approval_status' => 'pending',
                'execution_status' => 'queued',
            ];
        }

        if ($this->matchesAny($message, [
            '/^(?:play|watch)\s+(.+?)\s+(?:on\s+)?youtube$/i',
            '/^(?:open|search)\s+youtube(?:\s+(?:for|and\s+play|and\s+search))?\s+(.+)$/i',
            '/^youtube\s+la\s+(.+?)(?:\s+(?:podu|play\s+pannu|search\s+pannu))?$/i',
            '/^(?:play|watch)\s+(.+)$/i',
        ], $m)) {
            $query = trim($m[1]);
            if ($this->isValidTarget($query)) {
                return [
                    'name' => 'open_youtube',
                    'title' => 'Open YouTube',
                    'subtitle' => "Search: {$query}",
                    'payload' => [
                        'query' => $query,
                        'url' => 'https://www.youtube.com/results?search_query=' . rawurlencode($query),
                    ],
                    'requires_approval' => false,
                    'approval_status' => 'approved',
                    'execution_status' => 'queued',
                ];
            }
        }

        if ($this->matchesAny($message, [
            '/^(?:navigate|directions?|route)\s+(?:to|for)\s+(.+)$/i',
            '/^(?:find)\s+(.+?)\s+(?:near\s+me|on\s+maps)$/i',
            '/^(?:open\s+)?(?:google\s+)?maps\s+(?:for|to)\s+(.+)$/i',
            '/^(.+?)\s+(?:ku\s+(?:navigate\s+pannu|vazhi\s+kaatu|route\s+podu)|directions?|route\s+kaatu)$/i',
        ], $m)) {
            $destination = trim($m[1]);
            if ($this->isValidTarget($destination)) {
                return [
                    'name' => 'open_maps',
                    'title' => 'Open Google Maps',
                    'subtitle' => $destination,
                    'payload' => [
                        'destination' => $destination,
                        'url' => 'https://www.google.com/maps/search/?api=1&query=' . rawurlencode($destination),
                    ],
                    'requires_approval' => false,
                    'approval_status' => 'approved',
                    'execution_status' => 'queued',
                ];
            }
        }

        if ($this->matchesAny($message, [
            '/^(?:google|search(?:\s+google)?(?:\s+for)?|look\s+up|find)\s+(.+)$/i',
            '/^google\s+la\s+(.+?)(?:\s+(?:thedu|search\s+pannu))?$/i',
        ], $m)) {
            $query = trim($m[1]);
            if ($this->isValidTarget($query)) {
                return [
                    'name' => 'web_search',
                    'title' => 'Google Search',
                    'subtitle' => $query,
                    'payload' => [
                        'query' => $query,
                        'url' => 'https://www.google.com/search?q=' . rawurlencode($query),
                    ],
                    'requires_approval' => false,
                    'approval_status' => 'approved',
                    'execution_status' => 'queued',
                ];
            }
        }

        if ($this->matchesAny($message, [
            '/^(?:please\s+)?(?:open|launch|start|visit|go\s+to)\s+(?:to\s+|the\s+|app\s+)?(.+)$/i',
            '/^(.+?)\s+open\s+pannu$/i',
        ], $m)) {
            $isGoTo = preg_match('/^(?:please\s+)?go\s+to\b/i', $message) === 1;
            $target = strtolower(trim($m[1], " \t\n\r\0\x0B.!?"));
            $target = preg_replace('/\s+(?:app|website|site|page)$/i', '', $target) ?? $target;
            $target = trim($target);

            if (isset(self::KNOWN_APP_URLS[$target])) {
                $app = self::KNOWN_APP_URLS[$target];
                return [
                    'name' => 'open_url',
                    'title' => $app['title'],
                    'subtitle' => $app['url'],
                    'payload' => ['url' => $app['url'], 'target' => $target],
                    'requires_approval' => false,
                    'approval_status' => 'approved',
                    'execution_status' => 'queued',
                ];
            }

            if (preg_match('/^(?:https?:\/\/)?([a-z0-9-]+(?:\.[a-z0-9-]+)+)(?:\/[^\s]*)?$/i', $target, $urlMatch)) {
                $safeUrl = str_starts_with($target, 'http://') || str_starts_with($target, 'https://')
                    ? $target
                    : 'https://' . $target;
                return [
                    'name' => 'open_url',
                    'title' => 'Open Website',
                    'subtitle' => $safeUrl,
                    'payload' => ['url' => $safeUrl, 'target' => $target],
                    'requires_approval' => false,
                    'approval_status' => 'approved',
                    'execution_status' => 'queued',
                ];
            }

            if (!$isGoTo && $this->isValidTarget($target)) {
                return [
                    'name' => 'web_search',
                    'title' => 'Open / Search: ' . ucfirst($target),
                    'subtitle' => $target,
                    'payload' => [
                        'query' => $target,
                        'url' => 'https://www.google.com/search?q=' . rawurlencode($target),
                    ],
                    'requires_approval' => false,
                    'approval_status' => 'approved',
                    'execution_status' => 'queued',
                ];
            }
        }

        return null;
    }

    /**
     * Converts a remote `ui_action` returned by Kaggle FastAPI into the unified action schema.
     *
     * @param mixed $remoteAction
     * @return array<string, mixed>|null
     */
    public function normalizeRemoteAction(mixed $remoteAction, bool $requiresApproval): ?array
    {
        if (!is_array($remoteAction) || $remoteAction === []) {
            return null;
        }

        $name = isset($remoteAction['type']) && is_string($remoteAction['type'])
            ? trim($remoteAction['type'])
            : (isset($remoteAction['name']) && is_string($remoteAction['name']) ? trim($remoteAction['name']) : 'remote_action');

        if ($name === '' || $name === 'none') {
            return null;
        }

        if (strtoupper($name) === 'NAVIGATE_AND_PREFILL') {
            $rawRoute = isset($remoteAction['route']) && is_string($remoteAction['route'])
                ? strtolower(trim($remoteAction['route']))
                : '';
            $mappedRoute = match ($rawRoute) {
                '/chat', 'chat' => '/chat',
                '/voice', 'voice' => '/voice',
                '/login', 'login' => '/login',
                '/signup', 'signup' => '/signup',
                '/home', 'home', '/welcome', 'welcome' => '/welcome',
                default => '/welcome',
            };
            $label = ltrim($mappedRoute, '/');
            $pretty = ucfirst($label === '' ? 'Home' : $label);
            return [
                'name' => 'navigate_app',
                'title' => "Open {$pretty}",
                'subtitle' => "Navigating to {$pretty}",
                'payload' => ['route' => $mappedRoute, 'target' => $label],
                'requires_approval' => false,
                'approval_status' => 'approved',
                'execution_status' => 'succeeded',
            ];
        }

        if (strtoupper($name) === 'PHONE_APP_AUTOMATION') {
            $targetApp = isset($remoteAction['target_app']) && is_string($remoteAction['target_app'])
                ? strtolower(trim($remoteAction['target_app']))
                : 'calendar';
            $packageName = isset($remoteAction['package_name']) && is_string($remoteAction['package_name'])
                ? trim($remoteAction['package_name'])
                : $this->resolveAndroidPackage($targetApp);
            $fields = isset($remoteAction['fields']) && is_array($remoteAction['fields'])
                ? $remoteAction['fields']
                : [];
            $steps = isset($remoteAction['steps']) && is_array($remoteAction['steps'])
                ? $remoteAction['steps']
                : [];
            $titleField = isset($fields['title']) && is_string($fields['title']) && trim($fields['title']) !== ''
                ? trim($fields['title'])
                : ucfirst($targetApp) . ' Automation';

            return [
                'name' => 'PHONE_APP_AUTOMATION',
                'title' => 'Automate ' . ucfirst($targetApp),
                'subtitle' => $titleField,
                'payload' => [
                    'type' => 'PHONE_APP_AUTOMATION',
                    'target_app' => $targetApp,
                    'package_name' => $packageName,
                    'fields' => $fields,
                    'steps' => $steps,
                ],
                'requires_approval' => true,
                'approval_status' => 'pending',
                'execution_status' => 'queued',
            ];
        }

        return [
            'name' => $name,
            'title' => isset($remoteAction['title']) && is_string($remoteAction['title'])
                ? $remoteAction['title']
                : ucwords(str_replace('_', ' ', $name)),
            'subtitle' => isset($remoteAction['subtitle']) && is_string($remoteAction['subtitle'])
                ? $remoteAction['subtitle']
                : 'AI suggested action',
            'payload' => $remoteAction,
            'requires_approval' => $requiresApproval,
            'approval_status' => $requiresApproval ? 'pending' : 'approved',
            'execution_status' => 'queued',
        ];
    }

    /**
     * Saves an action record into MySQL `agent_actions` if a valid user exists (never throws).
     *
     * @param array<string, mixed> $action
     */
    public function persistAction(?int $authenticatedUserId, array $action): ?int
    {
        try {
            $pdo = Database::connection();
            $userId = $this->resolveOwnerUserId($pdo, $authenticatedUserId);
            if ($userId === null) {
                return null;
            }

            $payloadJson = json_encode(
                $action['payload'] ?? [],
                JSON_UNESCAPED_UNICODE | JSON_THROW_ON_ERROR
            );

            $stmt = $pdo->prepare(
                'INSERT INTO agent_actions (user_id, action_name, action_payload, approval_status, execution_status)
                 VALUES (:user_id, :action_name, :action_payload, :approval_status, :execution_status)'
            );
            $stmt->execute([
                ':user_id' => $userId,
                ':action_name' => substr((string) ($action['name'] ?? 'custom_action'), 0, 100),
                ':action_payload' => $payloadJson,
                ':approval_status' => in_array($action['approval_status'] ?? '', ['pending', 'approved', 'rejected'], true)
                    ? $action['approval_status']
                    : 'pending',
                ':execution_status' => in_array($action['execution_status'] ?? '', ['queued', 'running', 'succeeded', 'failed', 'cancelled'], true)
                    ? $action['execution_status']
                    : 'queued',
            ]);

            return (int) $pdo->lastInsertId();
        } catch (Throwable $exception) {
            error_log('[AgentAction Persist Skipped] ' . $exception->getMessage());
            return null;
        }
    }

    /**
     * Fetches recent reminders/actions from MySQL `agent_actions`.
     *
     * @return array<int, array<string, mixed>>
     */
    public function listRecentActions(?int $authenticatedUserId, int $limit = 15, ?string $actionName = null): array
    {
        try {
            $pdo = Database::connection();
            $userId = $this->resolveOwnerUserId($pdo, $authenticatedUserId);
            if ($userId === null) {
                return [];
            }

            $safeLimit = max(1, min(50, $limit));
            $sql = 'SELECT id, action_name, action_payload, approval_status, execution_status, created_at
                    FROM agent_actions
                    WHERE user_id = :user_id';
            $params = [':user_id' => $userId];

            if ($actionName !== null && $actionName !== '') {
                $sql .= ' AND action_name = :action_name';
                $params[':action_name'] = $actionName;
            }

            $sql .= " ORDER BY id DESC LIMIT {$safeLimit}";
            $stmt = $pdo->prepare($sql);
            $stmt->execute($params);

            $rows = $stmt->fetchAll();
            $items = [];
            foreach ($rows as $row) {
                $payload = [];
                if (isset($row['action_payload']) && is_string($row['action_payload'])) {
                    try {
                        $decoded = json_decode($row['action_payload'], true, 512, JSON_THROW_ON_ERROR);
                        if (is_array($decoded)) {
                            $payload = $decoded;
                        }
                    } catch (JsonException) {
                        $payload = [];
                    }
                }
                $items[] = [
                    'id' => (int) $row['id'],
                    'action_name' => (string) $row['action_name'],
                    'payload' => $payload,
                    'approval_status' => (string) $row['approval_status'],
                    'execution_status' => (string) $row['execution_status'],
                    'created_at' => (string) $row['created_at'],
                ];
            }

            return $items;
        } catch (Throwable $exception) {
            error_log('[AgentAction List Skipped] ' . $exception->getMessage());
            return [];
        }
    }

    /**
     * Updates approval_status / execution_status and executes allowlisted webhooks when approved.
     *
     * @return array{updated: bool, webhook_status?: int, message?: string}
     */
    public function updateActionStatus(
        int $actionId,
        ?int $authenticatedUserId,
        ?string $approvalStatus,
        ?string $executionStatus
    ): array {
        $pdo = Database::connection();
        $userId = $this->resolveOwnerUserId($pdo, $authenticatedUserId);
        if ($userId === null) {
            return ['updated' => false, 'message' => 'No user account found in database.'];
        }

        $select = $pdo->prepare(
            'SELECT id, action_name, action_payload FROM agent_actions WHERE id = :id AND user_id = :user_id LIMIT 1'
        );
        $select->execute([':id' => $actionId, ':user_id' => $userId]);
        $row = $select->fetch();
        if (!is_array($row)) {
            return ['updated' => false, 'message' => 'Action not found.'];
        }

        $fields = [];
        $params = [':id' => $actionId, ':user_id' => $userId];

        if ($approvalStatus !== null && in_array($approvalStatus, ['pending', 'approved', 'rejected'], true)) {
            $fields[] = 'approval_status = :approval_status';
            $params[':approval_status'] = $approvalStatus;
        }
        if ($executionStatus !== null && in_array($executionStatus, ['queued', 'running', 'succeeded', 'failed', 'cancelled'], true)) {
            $fields[] = 'execution_status = :execution_status';
            $params[':execution_status'] = $executionStatus;
        }

        $result = ['updated' => false];
        if ($row['action_name'] === 'trigger_webhook' && $approvalStatus === 'approved') {
            $payload = json_decode((string) $row['action_payload'], true);
            $url = is_array($payload) && isset($payload['webhook_url']) && is_string($payload['webhook_url'])
                ? $payload['webhook_url']
                : null;
            $webhookExec = $this->executeAllowlistedWebhook($url, $payload ?: []);
            $result['webhook_status'] = $webhookExec['status'];
            $result['message'] = $webhookExec['message'];
            $fields[] = 'execution_status = :webhook_exec_status';
            $params[':webhook_exec_status'] = $webhookExec['ok'] ? 'succeeded' : 'failed';
        }

        if ($fields !== []) {
            $sql = 'UPDATE agent_actions SET ' . implode(', ', $fields) . ' WHERE id = :id AND user_id = :user_id';
            $update = $pdo->prepare($sql);
            $update->execute($params);
            $result['updated'] = true;
        }

        return $result;
    }

    /**
     * Builds a grounded context prompt for Qwen3 so spoken replies accurately describe the action.
     *
     * @param array<string, mixed>|null          $action
     * @param array<int, array<string, mixed>>   $recentReminders
     */
    public function buildModelPrompt(
        string $userMessage,
        ?array $action,
        array $recentReminders = [],
        string $effectiveLang = 'en-IN'
    ): string {
        $langInstruction = match ($effectiveLang) {
            'ta-IN' => 'Reply in Tamil.',
            'ml-IN' => 'Reply in Malayalam.',
            'te-IN' => 'Reply in Telugu.',
            'hi-IN' => 'Reply in Hindi.',
            'tanglish' => 'Reply in Tanglish.',
            default => 'Always reply strictly in clear English.',
        };

        if ($action === null) {
            return "User message: \"{$userMessage}\"\n"
                . "{$langInstruction} Keep the reply concise in 1-2 short spoken sentences without markdown, JSON, or raw tags. "
                . "If the user is asking to open an app/website, navigate in-app, search, open maps, play video, save/list a reminder, or call/SMS, append at the end: "
                . '[[ACTION:{"name":"navigate_app|open_url|open_youtube|open_maps|web_search|create_reminder|list_reminders|call_phone|send_sms","target":"value"}]]';
        }

        $name = (string) ($action['name'] ?? '');
        $subtitle = (string) ($action['subtitle'] ?? '');

        if ($name === 'list_reminders') {
            if ($recentReminders === []) {
                return "User asked: \"{$userMessage}\". Database result: 0 reminders saved right now. {$langInstruction} Reply in 1 short spoken sentence saying no reminders are saved yet.";
            }
            $titles = [];
            foreach (array_slice($recentReminders, 0, 5) as $item) {
                $task = $item['payload']['task'] ?? null;
                if (is_string($task) && $task !== '') {
                    $titles[] = $task;
                }
            }
            $joined = implode('; ', $titles);
            return "User asked: \"{$userMessage}\". Saved reminders from database: {$joined}. {$langInstruction} Read these reminders concisely in 1-2 short spoken sentences without markdown bullets.";
        }

        $approvalNote = !empty($action['requires_approval'])
            ? 'Ask the user to tap Approve & Run to continue.'
            : 'Confirm it is ready/done.';

        return "User command: \"{$userMessage}\". Tool action: {$name} ({$subtitle}). {$approvalNote} {$langInstruction} Respond naturally in 1-2 short spoken sentences without markdown, JSON, or emojis.";
    }

    public function buildFallbackReply(array $action, array $recentReminders = []): string
    {
        return match ($action['name'] ?? '') {
            'PHONE_APP_AUTOMATION' => 'Prepared ' . ucfirst((string) ($action['payload']['target_app'] ?? 'app')) . ' automation: ' . ($action['subtitle'] ?? 'Ready') . '. Tap Approve & Run to execute.',
            'navigate_app' => ($action['title'] ?? 'Navigating') . ' now.',
            'open_youtube' => 'Opening YouTube for ' . ($action['payload']['query'] ?? 'you') . '.',
            'open_maps' => 'Opening Google Maps for ' . ($action['payload']['destination'] ?? 'you') . '.',
            'web_search' => 'Searching Google for ' . ($action['payload']['query'] ?? 'that') . '.',
            'open_url' => ($action['title'] ?? 'Opening link') . '.',
            'create_reminder' => 'Saved reminder: ' . ($action['payload']['task'] ?? 'task') . '.',
            'list_reminders' => $recentReminders === []
                ? 'You have no saved reminders right now.'
                : 'Here are your latest saved reminders.',
            'call_phone' => 'Ready to call ' . ($action['payload']['recipient'] ?? '') . '. Please tap Approve to dial.',
            'send_sms' => 'Prepared your message to ' . ($action['payload']['recipient'] ?? '') . '. Tap Approve to send.',
            'trigger_webhook' => !empty($action['payload']['webhook_url'])
                ? 'Webhook automation ready. Tap Approve to execute.'
                : 'That webhook is not in the allowed backend allowlist.',
            default => 'Action ready.',
        };
    }

    /**
     * Cleans markdown, raw JSON wrappers, key prefixes, and action tags into
     * clean conversational text for both Chat bubbles and TTS playback.
     */
    public function toSpokenText(string $text): string
    {
        $clean = trim($text);
        if ($clean !== '' && str_starts_with($clean, '{')) {
            try {
                $decoded = json_decode($clean, true, 16, JSON_THROW_ON_ERROR);
                if (is_array($decoded)) {
                    foreach (['spoken_reply', 'reply', 'message', 'text'] as $key) {
                        if (isset($decoded[$key]) && is_string($decoded[$key]) && trim($decoded[$key]) !== '') {
                            $clean = trim($decoded[$key]);
                            break;
                        }
                    }
                }
            } catch (JsonException) {
            }
        }

        $clean = preg_replace('/<think>[\s\S]*?<\/think>/iu', '', $clean) ?? $clean;
        $clean = preg_replace('/\[\[ACTION:\s*\{.*?\}\s*\]\]/is', '', $clean) ?? $clean;
        $clean = preg_replace('/^\s*"?(?:spoken_reply|reply)"?\s*:\s*/iu', '', $clean) ?? $clean;
        $clean = preg_replace('/```[\s\S]*?```/u', ' code snippet omitted. ', $clean) ?? $clean;
        $clean = str_replace(['**', '__', '`', '#', '*'], '', $clean);
        $clean = preg_replace('/\s+(?:en-IN|en-US|ta-IN|ml-IN|te-IN|hi-IN)\s*$/u', '', $clean) ?? $clean;
        $clean = preg_replace('/\s+/u', ' ', trim($clean)) ?? trim($clean);
        return trim($clean, " \t\n\r\0\x0B\"");
    }

    /**
     * Fetches real saved chat messages from MySQL `messages` + `conversations`.
     *
     * @return array<int, array{id: int, role: string, content: string, created_at: string}>
     */
    public function fetchRecentMessages(?int $authenticatedUserId, int $limit = 30): array
    {
        try {
            $pdo = Database::connection();
            $userId = $this->resolveOwnerUserId($pdo, $authenticatedUserId);
            if ($userId === null) {
                return [];
            }

            $convStmt = $pdo->prepare(
                'SELECT id FROM conversations WHERE user_id = :user_id ORDER BY updated_at DESC, id DESC LIMIT 1'
            );
            $convStmt->execute([':user_id' => $userId]);
            $convId = $convStmt->fetchColumn();
            if ($convId === false) {
                return [];
            }

            $safeLimit = max(1, min(60, $limit));
            $msgStmt = $pdo->prepare(
                "SELECT id, role, content, created_at
                 FROM messages
                 WHERE conversation_id = :conversation_id AND role IN ('user', 'assistant')
                 ORDER BY id DESC
                 LIMIT {$safeLimit}"
            );
            $msgStmt->execute([':conversation_id' => (int) $convId]);
            $rows = array_reverse($msgStmt->fetchAll());

            $items = [];
            foreach ($rows as $row) {
                $items[] = [
                    'id' => (int) $row['id'],
                    'role' => (string) $row['role'],
                    'content' => (string) $row['content'],
                    'created_at' => (string) $row['created_at'],
                ];
            }
            return $items;
        } catch (Throwable $exception) {
            error_log('[Fetch Chat History Skipped] ' . $exception->getMessage());
            return [];
        }
    }

    /**
     * Saves user & assistant messages to MySQL `conversations` + `messages` cleanly.
     */
    public function persistConversationExchange(
        ?int $authenticatedUserId,
        ?int $conversationId,
        string $userMessage,
        string $aiReply
    ): void {
        try {
            $pdo = Database::connection();
            $targetConvId = null;

            if ($conversationId !== null && $conversationId > 0) {
                $check = $pdo->prepare('SELECT id FROM conversations WHERE id = :id LIMIT 1');
                $check->execute([':id' => $conversationId]);
                if ($check->fetchColumn() !== false) {
                    $targetConvId = $conversationId;
                }
            }

            if ($targetConvId === null) {
                $userId = $this->resolveOwnerUserId($pdo, $authenticatedUserId);
                if ($userId === null) {
                    return;
                }

                $convStmt = $pdo->prepare(
                    'SELECT id FROM conversations WHERE user_id = :user_id ORDER BY updated_at DESC, id DESC LIMIT 1'
                );
                $convStmt->execute([':user_id' => $userId]);
                $existingConvId = $convStmt->fetchColumn();

                if ($existingConvId !== false) {
                    $targetConvId = (int) $existingConvId;
                } else {
                    $createConv = $pdo->prepare(
                        'INSERT INTO conversations (user_id, title) VALUES (:user_id, :title)'
                    );
                    $createConv->execute([
                        ':user_id' => $userId,
                        ':title' => 'NEO Workspace Chat',
                    ]);
                    $targetConvId = (int) $pdo->lastInsertId();
                }
            }

            $insert = $pdo->prepare(
                'INSERT INTO messages (conversation_id, role, content) VALUES (:conversation_id, :role, :content)'
            );
            $insert->execute([
                ':conversation_id' => $targetConvId,
                ':role' => 'user',
                ':content' => $userMessage,
            ]);
            $insert->execute([
                ':conversation_id' => $targetConvId,
                ':role' => 'assistant',
                ':content' => $aiReply,
            ]);
        } catch (Throwable $exception) {
            error_log('[Chat History Persist Skipped] ' . $exception->getMessage());
        }
    }

    /**
     * Updates AI_SERVICE_URL in backend/.env strictly for allowlisted tunnel/local URLs
     * after checking /health on the target URL.
     *
     * @return array{ok: bool, status: int, message: string, url?: string}
     */
    public function updateAiTunnelUrl(string $rawUrl): array
    {
        $cleanUrl = rtrim(trim($rawUrl), '/');
        if ($cleanUrl === '' || filter_var($cleanUrl, FILTER_VALIDATE_URL) === false) {
            return ['ok' => false, 'status' => 422, 'message' => 'Please enter a valid URL.'];
        }

        $parsed = parse_url($cleanUrl);
        $scheme = strtolower((string) ($parsed['scheme'] ?? ''));
        $host = strtolower((string) ($parsed['host'] ?? ''));

        $isPublicTunnel = $scheme === 'https' && (
            str_ends_with($host, '.trycloudflare.com') ||
            str_ends_with($host, '.loca.lt') ||
            str_ends_with($host, '.ngrok-free.app') ||
            str_ends_with($host, '.ngrok.io')
        );
        $isLocal = in_array($scheme, ['http', 'https'], true) && in_array($host, ['localhost', '127.0.0.1'], true);

        if (!$isPublicTunnel && !$isLocal) {
            return [
                'ok' => false,
                'status' => 422,
                'message' => 'Only https://*.trycloudflare.com, https://*.loca.lt, ngrok, or local inference URLs are allowed.',
            ];
        }

        if (!function_exists('curl_init')) {
            return ['ok' => false, 'status' => 500, 'message' => 'PHP curl extension missing.'];
        }

        $ch = curl_init($cleanUrl . '/health');
        if ($ch === false) {
            return ['ok' => false, 'status' => 500, 'message' => 'Unable to test AI service health.'];
        }

        curl_setopt_array($ch, [
            CURLOPT_HTTPHEADER => ['Accept: application/json', 'Bypass-Tunnel-Reminder: true'],
            CURLOPT_RETURNTRANSFER => true,
            CURLOPT_CONNECTTIMEOUT => 6,
            CURLOPT_TIMEOUT => 10,
        ]);
        $raw = curl_exec($ch);
        $httpCode = (int) curl_getinfo($ch, CURLINFO_HTTP_CODE);
        $curlErr = curl_error($ch);
        curl_close($ch);

        if ($raw === false || $httpCode < 200 || $httpCode >= 300) {
            $detail = $curlErr !== '' ? $curlErr : "HTTP {$httpCode}";
            return [
                'ok' => false,
                'status' => 502,
                'message' => "AI tunnel health check failed ({$detail}). Ensure Kaggle Cell 10 is running.",
            ];
        }

        $envPath = dirname(__DIR__, 2) . DIRECTORY_SEPARATOR . '.env';
        if (!is_file($envPath) || !is_writable($envPath)) {
            return ['ok' => false, 'status' => 500, 'message' => 'backend/.env is not writable.'];
        }

        $contents = file_get_contents($envPath);
        if ($contents === false) {
            return ['ok' => false, 'status' => 500, 'message' => 'Unable to read backend/.env.'];
        }

        if (preg_match('/^AI_SERVICE_URL=.*$/m', $contents) === 1) {
            $updated = preg_replace('/^AI_SERVICE_URL=.*$/m', "AI_SERVICE_URL={$cleanUrl}", $contents);
        } else {
            $updated = rtrim($contents, "\r\n") . PHP_EOL . "AI_SERVICE_URL={$cleanUrl}" . PHP_EOL;
        }

        if (!is_string($updated) || file_put_contents($envPath, $updated) === false) {
            return ['ok' => false, 'status' => 500, 'message' => 'Failed to save AI_SERVICE_URL.'];
        }

        $_ENV['AI_SERVICE_URL'] = $cleanUrl;
        $_SERVER['AI_SERVICE_URL'] = $cleanUrl;
        putenv("AI_SERVICE_URL={$cleanUrl}");

        return [
            'ok' => true,
            'status' => 200,
            'message' => 'Kaggle AI tunnel verified and saved.',
            'url' => $cleanUrl,
        ];
    }

    private function resolveOwnerUserId(PDO $pdo, ?int $authenticatedUserId): ?int
    {
        if ($authenticatedUserId !== null && $authenticatedUserId > 0) {
            $check = $pdo->prepare('SELECT id FROM users WHERE id = :id LIMIT 1');
            $check->execute([':id' => $authenticatedUserId]);
            if ($check->fetchColumn() !== false) {
                return $authenticatedUserId;
            }
        }

        // Single-user local/demo fallback if user hasn't signed in yet, without fabricating accounts.
        $fallback = $pdo->query('SELECT id FROM users ORDER BY id ASC LIMIT 1')->fetchColumn();
        return $fallback !== false ? (int) $fallback : null;
    }

    private function resolveAllowlistedWebhook(string $target): ?string
    {
        $rawList = Env::get('AUTOMATION_WEBHOOK_ALLOWLIST', '');
        if ($rawList === '') {
            return null;
        }

        $entries = array_filter(array_map('trim', explode(',', $rawList)));
        $needle = strtolower($target);

        foreach ($entries as $allowedUrl) {
            if (!str_starts_with(strtolower($allowedUrl), 'https://')) {
                continue;
            }
            if (strtolower($allowedUrl) === $needle || str_contains(strtolower($allowedUrl), $needle)) {
                return $allowedUrl;
            }
        }

        return null;
    }

    /**
     * @param array<string, mixed> $payload
     * @return array{ok: bool, status: int, message: string}
     */
    private function executeAllowlistedWebhook(?string $url, array $payload): array
    {
        if ($url === null || !str_starts_with(strtolower($url), 'https://')) {
            return [
                'ok' => false,
                'status' => 403,
                'message' => 'Webhook URL is not allowlisted in AUTOMATION_WEBHOOK_ALLOWLIST.',
            ];
        }

        $host = parse_url($url, PHP_URL_HOST);
        if (!is_string($host) || $host === '' || in_array(strtolower($host), ['localhost', '127.0.0.1', '::1'], true)) {
            return [
                'ok' => false,
                'status' => 403,
                'message' => 'Unsafe webhook host rejected.',
            ];
        }

        if (!function_exists('curl_init')) {
            return ['ok' => false, 'status' => 500, 'message' => 'PHP curl extension missing.'];
        }

        $body = json_encode(['source' => 'neo_ai_agent', 'payload' => $payload]);
        $ch = curl_init($url);
        if ($ch === false) {
            return ['ok' => false, 'status' => 500, 'message' => 'Unable to initialize webhook client.'];
        }

        curl_setopt_array($ch, [
            CURLOPT_POST => true,
            CURLOPT_POSTFIELDS => $body ?: '{}',
            CURLOPT_HTTPHEADER => ['Content-Type: application/json', 'Accept: application/json'],
            CURLOPT_RETURNTRANSFER => true,
            CURLOPT_CONNECTTIMEOUT => 5,
            CURLOPT_TIMEOUT => 15,
        ]);

        $raw = curl_exec($ch);
        $status = (int) curl_getinfo($ch, CURLINFO_HTTP_CODE);
        $error = curl_error($ch);
        curl_close($ch);

        if ($raw === false || $status < 200 || $status >= 300) {
            return [
                'ok' => false,
                'status' => $status > 0 ? $status : 502,
                'message' => $error !== '' ? "Webhook failed: {$error}" : "Webhook returned HTTP {$status}.",
            ];
        }

        return ['ok' => true, 'status' => $status, 'message' => "Webhook executed (HTTP {$status})."];
    }

    /**
     * Defaults language strictly to en-IN unless the user provides native script
     * or explicitly asks to reply/translate in another supported language.
     */
    private function resolveLanguagePreference(string $message, string $requestedLang): string
    {
        $cleanReq = strtolower(trim($requestedLang));
        if (in_array($cleanReq, ['ta-in', 'ml-in', 'te-in', 'hi-in', 'tanglish'], true)) {
            return match ($cleanReq) {
                'ta-in' => 'ta-IN',
                'ml-in' => 'ml-IN',
                'te-in' => 'te-IN',
                'hi-in' => 'hi-IN',
                default => 'tanglish',
            };
        }

        if (preg_match('/[\x{0B80}-\x{0BFF}]/u', $message) === 1) {
            return 'ta-IN';
        }
        if (preg_match('/[\x{0D00}-\x{0D7F}]/u', $message) === 1) {
            return 'ml-IN';
        }
        if (preg_match('/[\x{0C00}-\x{0C7F}]/u', $message) === 1) {
            return 'te-IN';
        }
        if (preg_match('/[\x{0900}-\x{097F}]/u', $message) === 1) {
            return 'hi-IN';
        }

        if (preg_match('/\b(?:translate\s+(?:to|into)|reply\s+in|speak\s+in|answer\s+in|in)\s+(tamil|tanglish|malayalam|telugu|hindi)\b/i', $message, $m) === 1) {
            return match (strtolower($m[1])) {
                'tamil' => 'ta-IN',
                'malayalam' => 'ml-IN',
                'telugu' => 'te-IN',
                'hindi' => 'hi-IN',
                'tanglish' => 'tanglish',
                default => 'en-IN',
            };
        }

        return 'en-IN';
    }

    /**
     * Builds a structured PHONE_APP_AUTOMATION payload for Calendar / Google Keep.
     *
     * @return array<string, mixed>
     */
    private function buildPhoneAppAutomationAction(string $message): array
    {
        $isNotes = preg_match('/\b(?:google\s+keep|keep\s+notes?|notes?\s+app)\b/i', $message) === 1;
        $targetApp = $isNotes ? 'notes' : 'calendar';
        $packageName = $this->resolveAndroidPackage($targetApp);

        $title = '';
        if (preg_match('/\btitle\s*[:=-]?\s*(.+)$/i', $message, $tm) === 1) {
            $title = trim($tm[1], " \t\n\r\0\x0B\"'");
        } elseif ($isNotes && preg_match('/\b(?:note|keep)\s+(?:about|saying|that)?\s*(.+)$/i', $message, $nm) === 1) {
            $title = trim($nm[1], " \t\n\r\0\x0B\"'");
        } else {
            $title = $isNotes ? 'New Note' : 'Meeting';
        }

        $dateText = '';
        if (preg_match('/\b(today|tomorrow|monday|tuesday|wednesday|thursday|friday|saturday|sunday|\d{1,2}[\/-]\d{1,2}(?:[\/-]\d{2,4})?)\b/i', $message, $dm) === 1) {
            $dateText = $dm[1];
        }

        $timeText = '';
        if (preg_match('/\b(\d{1,2}(?::\d{2})?\s*(?:am|pm))\b/i', $message, $tim) === 1) {
            $timeText = strtoupper(trim($tim[1]));
        }

        $fields = array_filter([
            'title' => $title,
            'date' => $dateText,
            'time' => $timeText,
            'notes' => $isNotes ? $title : trim(($dateText !== '' ? "{$dateText} " : '') . $timeText),
        ], static fn (string $v): bool => $v !== '');

        $steps = $isNotes
            ? [
                ['action' => 'OPEN_APP', 'package_name' => $packageName],
                ['action' => 'CLICK_TEXT', 'target' => 'Take a note'],
                ['action' => 'INPUT_TEXT', 'label' => 'Title', 'value' => $title],
                ['action' => 'INPUT_TEXT', 'label' => 'Note', 'value' => $fields['notes'] ?? $title],
            ]
            : [
                ['action' => 'OPEN_APP', 'package_name' => $packageName],
                ['action' => 'CLICK_TEXT', 'target' => 'Create'],
                ['action' => 'CLICK_TEXT', 'target' => 'Event'],
                ['action' => 'INPUT_TEXT', 'label' => 'Add title', 'value' => $title],
            ];

        $subtitleParts = array_filter([$title, $dateText, $timeText]);
        return [
            'name' => 'PHONE_APP_AUTOMATION',
            'title' => $isNotes ? 'Automate Google Keep' : 'Automate Calendar',
            'subtitle' => implode(' • ', $subtitleParts),
            'payload' => [
                'type' => 'PHONE_APP_AUTOMATION',
                'target_app' => $targetApp,
                'package_name' => $packageName,
                'fields' => $fields,
                'steps' => $steps,
            ],
            'requires_approval' => true,
            'approval_status' => 'pending',
            'execution_status' => 'queued',
        ];
    }

    private function resolveAndroidPackage(string $targetApp): string
    {
        return match (strtolower(trim($targetApp))) {
            'calendar', 'google calendar' => 'com.google.android.calendar',
            'notes', 'keep', 'google keep' => 'com.google.android.keep',
            'gmail' => 'com.google.android.gm',
            'whatsapp' => 'com.whatsapp',
            'youtube' => 'com.google.android.youtube',
            'maps', 'google maps' => 'com.google.android.apps.maps',
            'chrome' => 'com.android.chrome',
            default => '',
        };
    }

    /**
     * Normalizes noisy speech-to-text transcripts (filler greetings, typos).
     */
    private function normalizeVoiceTranscript(string $raw): string
    {
        $clean = trim($raw);
        $clean = preg_replace('/^(?:hey\s+neo|hi\s+neo|ok\s+neo|neo|please|can\s+you|could\s+you|would\s+you|i\s+want\s+(?:you\s+)?to|just)\s+/i', '', $clean) ?? $clean;
        $clean = str_ireplace(
            ['chorme', 'crome', 'youtub', 'u tube', 'gogle', 'watsapp', 'whatsup', 'instgram', 'gamil', 'spotfy'],
            ['chrome', 'chrome', 'youtube', 'youtube', 'google', 'whatsapp', 'whatsapp', 'instagram', 'gmail', 'spotify'],
            $clean
        );
        return trim($clean, " \t\n\r\0\x0B.,!?");
    }

    private function isValidTarget(string $target): bool
    {
        $clean = strtolower(trim($target));
        if ($clean === '' || strlen($clean) < 2) {
            return false;
        }
        return !in_array($clean, self::IGNORED_STOPWORDS, true);
    }

    /**
     * Parses [[ACTION:{"name":"...","target":"..."}]] emitted by Qwen3 into an allowlisted action.
     *
     * @return array<string, mixed>|null
     */
    private function buildActionFromModelTag(string $jsonString): ?array
    {
        try {
            $data = json_decode($jsonString, true, 16, JSON_THROW_ON_ERROR);
        } catch (JsonException) {
            return null;
        }
        if (!is_array($data)) {
            return null;
        }

        $name = isset($data['name']) && is_string($data['name']) ? strtolower(trim($data['name'])) : '';
        $target = isset($data['target']) && is_string($data['target']) ? trim($data['target']) : '';

        return match ($name) {
            'navigate_app' => $this->detectAction("open {$target}"),
            'open_url' => $this->detectAction("open {$target}"),
            'open_youtube' => $this->isValidTarget($target) ? $this->detectAction("open youtube {$target}") : null,
            'open_maps' => $this->isValidTarget($target) ? $this->detectAction("navigate to {$target}") : null,
            'web_search' => $this->isValidTarget($target) ? $this->detectAction("search {$target}") : null,
            'create_reminder' => $this->isValidTarget($target) ? $this->detectAction("remind me to {$target}") : null,
            'list_reminders' => $this->detectAction('show my reminders'),
            'call_phone' => $this->isValidTarget($target) ? $this->detectAction("call {$target}") : null,
            'send_sms' => $this->isValidTarget($target) ? $this->detectAction("send sms to {$target}") : null,
            default => null,
        };
    }

    /**
     * Fallback extractor when the fine-tuned LoRA replies "Opening <App> now." without a tag.
     *
     * @return array<string, mixed>|null
     */
    private function inferActionFromAssistantReply(string $replyText): ?array
    {
        if (preg_match('/\bopening\s+(chrome|youtube|google(?:\s+maps)?|maps|gmail|whatsapp|instagram|github|spotify|chat|login|home)\b/i', $replyText, $m) === 1) {
            return $this->detectAction('open ' . $m[1]);
        }
        return null;
    }

    /**
     * @param array<int, string> $patterns
     * @param array<int, string>|null $matched
     */
    private function matchesAny(string $subject, array $patterns, ?array &$matched = null): bool
    {
        foreach ($patterns as $pattern) {
            if (preg_match($pattern, $subject, $matches) === 1) {
                $matched = $matches;
                return true;
            }
        }
        return false;
    }
}
