<?php

declare(strict_types=1);

namespace NeoAi\Services;

use JsonException;
use NeoAi\Config\CaBundle;
use NeoAi\Config\Database;
use NeoAi\Config\Env;
use NeoAi\Core\HttpClient;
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
        float $temperature = 0.6,
        string $documentContext = ''
    ): array {
        $effectiveLang = $this->resolveLanguagePreference($message, $preferredLang);
        if ($documentContext === '') {
            $gmeetClarification = $this->resolveGmeetScheduleClarification($message, $history, $effectiveLang);
            if ($gmeetClarification !== null) {
                return [
                    'reply' => $gmeetClarification,
                    'spoken_reply' => $this->toSpokenText($gmeetClarification),
                    'detected_lang' => $effectiveLang,
                    'action' => null,
                    'requires_approval' => false,
                    'audio_base64' => null,
                ];
            }
        }

        $action = $this->detectAction($message, $history);
        $recentReminders = [];

        if ($action !== null && $action['name'] === 'list_reminders') {
            $recentReminders = $this->listRecentActions($userId, 8, 'create_reminder');
            $action['payload']['items'] = $recentReminders;
        }

        $profileService = new ProfileService();
        $profileCapture = ($userId !== null && $action === null)
            ? $profileService->tryCapturePersonalInfoFromMessage($userId, $message)
            : null;
        $isExplicitProfileQuery = $action === null
            && $documentContext === ''
            && $userId !== null
            && $this->isPersonalInfoQuery($message);
        $includeDbStats = $isExplicitProfileQuery && $this->isStatsQuery($message);
        $personalContext = $isExplicitProfileQuery
            ? $profileService->buildPromptContext($userId, $includeDbStats)
            : '';

        if ($profileCapture !== null) {
            $aiResult = [
                'reply' => $profileCapture,
                'detected_lang' => $effectiveLang,
                'remote_action' => null,
                'requires_approval' => false,
                'audio_base64' => null,
            ];
        } elseif ($action !== null && $action['name'] !== 'list_reminders' && $effectiveLang === 'en-IN') {
            $aiResult = [
                'reply' => $this->buildFallbackReply($action, $recentReminders),
                'detected_lang' => 'en-IN',
                'remote_action' => null,
                'requires_approval' => !empty($action['requires_approval']),
                'audio_base64' => null,
            ];
        } elseif ($isExplicitProfileQuery && $personalContext !== '' && $effectiveLang === 'en-IN') {
            $aiResult = [
                'reply' => $this->buildPersonalInfoReply($profileService, $userId, $message, $includeDbStats),
                'detected_lang' => 'en-IN',
                'remote_action' => null,
                'requires_approval' => false,
                'audio_base64' => null,
            ];
        } else {
            $promptForModel = $this->buildModelPrompt(
                $message,
                $action,
                $recentReminders,
                $effectiveLang,
                $personalContext,
                $profileCapture,
                $documentContext
            );
            $cleanHistory = $this->normalizeHistory($history);
            $sessionId = $userId !== null ? 'user_' . $userId : 'default_session';

            try {
                $aiResult = $aiService->generateAgentResult(
                    $promptForModel,
                    $cleanHistory,
                    $effectiveLang,
                    $sessionId,
                    $maxNewTokens,
                    $temperature,
                    $message
                );

                // Prevent unexpected Devanagari Hindi / non-English script drift when user asked in English/Tanglish.
                if (in_array($effectiveLang, ['en-IN', 'tanglish'], true)
                    && preg_match('/[\x{0900}-\x{0D7F}]/u', (string) ($aiResult['reply'] ?? '')) === 1
                ) {
                    $strictEnglishPrompt = "Reply ONLY in clear English (ASCII letters, NO Hindi/Devanagari/Tamil/Telugu/Malayalam scripts). Answer concisely in 1-2 sentences: {$message}";
                    $retryResult = $aiService->generateAgentResult(
                        $strictEnglishPrompt,
                        $cleanHistory,
                        'en-IN',
                        $sessionId,
                        $maxNewTokens,
                        0.4,
                        $message
                    );
                    if (preg_match('/[\x{0900}-\x{0D7F}]/u', (string) ($retryResult['reply'] ?? '')) !== 1) {
                        $aiResult = $retryResult;
                    } else {
                        $aiResult['reply'] = $action !== null
                            ? $this->buildFallbackReply($action, $recentReminders)
                            : 'I can help with that—could you rephrase your question in English?';
                    }
                }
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
        }

        $replyText = (string) $aiResult['reply'];
        if (preg_match('/\[\[ACTION:\s*(\{.*?\})\s*\]\]/is', $replyText, $tagMatch) === 1) {
            $replyText = trim(preg_replace('/\[\[ACTION:\s*\{.*?\}\s*\]\]/is', '', $replyText) ?? $replyText);
            if ($action === null) {
                $action = $this->buildActionFromModelTag($tagMatch[1]);
            }
        } elseif ($action === null && preg_match('/\{[\s\S]*"intent"\s*:\s*"(?:create|update|toggle|disable|enable|delete)_schedule"[\s\S]*\}/i', $replyText, $rawJsonMatch) === 1) {
            $action = $this->buildHealthScheduleActionFromAiJson($rawJsonMatch[0]);
            if ($action !== null) {
                $replyText = $this->buildFallbackReply($action, $recentReminders);
            }
        }

        if ($action === null && $aiResult['remote_action'] !== null && !$this->isSmallTalkGreeting($message)) {
            $action = $this->normalizeRemoteAction(
                $aiResult['remote_action'],
                $aiResult['requires_approval']
            );
        }

        if ($action === null) {
            $action = $this->inferActionFromAssistantReply($replyText);
        }

        $immediateSafeActions = [
            'list_reminders',
            'screen_ui_action',
            'navigate_app',
            'open_phone_app',
            'open_url',
            'open_maps',
            'open_youtube',
            'web_search',
        ];
        if ($action !== null && !in_array($action['name'], $immediateSafeActions, true)) {
            $action['requires_approval'] = true;
            if (($action['approval_status'] ?? '') === '' || $action['approval_status'] === 'approved') {
                $action['approval_status'] = 'pending';
            }
            if (($action['execution_status'] ?? '') === 'succeeded') {
                $action['execution_status'] = 'queued';
            }
        }

        if ($action !== null) {
            $actionId = $this->persistAction($userId, $action);
            if ($actionId !== null) {
                $action['id'] = $actionId;
            }
        }

        $displayReply = $this->toDisplayMarkdown($replyText);
        $cleanSpoken = $this->toSpokenText($replyText);
        if ($displayReply === '' && $action !== null) {
            $displayReply = $this->buildFallbackReply($action, $recentReminders);
            $cleanSpoken = $displayReply;
        } elseif ($cleanSpoken === '' && $displayReply !== '') {
            $cleanSpoken = $this->toSpokenText($displayReply);
        }

        return [
            'reply' => $displayReply,
            'spoken_reply' => $cleanSpoken,
            'detected_lang' => $effectiveLang === 'en-IN'
                ? 'en-IN'
                : ($aiResult['detected_lang'] !== '' && $aiResult['detected_lang'] !== 'en-IN'
                    ? $aiResult['detected_lang']
                    : $effectiveLang),
            'action' => $action,
            'requires_approval' => $action !== null
                ? !empty($action['requires_approval'])
                : $aiResult['requires_approval'],
            'audio_base64' => $aiResult['audio_base64'] ?? null,
        ];
    }

    /**
     * Detects an allowlisted automation action from user speech/text, connecting
     * short/similar follow-up turns with recent conversation history when needed.
     *
     * @param array<int, array{role: string, content: string}> $history
     * @return array<string, mixed>|null
     */
    public function detectAction(string $rawMessage, array $history = []): ?array
    {
        $gmeetState = $this->analyzeGmeetScheduleConversation($rawMessage, $history);
        if ($gmeetState !== null) {
            if (!empty($gmeetState['cancelled']) ||
                !empty($gmeetState['missing_time']) ||
                !empty($gmeetState['missing_description'])) {
                return null;
            }
            return $this->buildScheduledGmeetAction(
                (string) ($gmeetState['date'] ?? 'today'),
                (string) ($gmeetState['time'] ?? ''),
                (string) ($gmeetState['description'] ?? ''),
                (string) ($gmeetState['recipient'] ?? '')
            );
        }

        $direct = $this->detectActionSingle($rawMessage);
        if ($direct !== null) {
            if (($direct['name'] ?? '') === 'send_sms' &&
                in_array(strtolower(trim((string) ($direct['payload']['message'] ?? ''))), ['it', 'this', 'that', 'link', 'meet', 'meet link'], true)) {
                $followUp = $this->detectFollowUpAction($rawMessage, $history);
                if ($followUp !== null) {
                    return $followUp;
                }
            }
            return $direct;
        }
        return $this->detectFollowUpAction($rawMessage, $history);
    }

    /**
     * Connects follow-up voice/chat messages (like "2:00 p.m.", "say hello",
     * "send it to Mahaa on whatsapp", or "Appa") with the previous similar turn.
     *
     * @param array<int, array{role: string, content: string}> $history
     * @return array<string, mixed>|null
     */
    private function detectFollowUpAction(string $rawMessage, array $history): ?array
    {
        $followUp = $this->normalizeVoiceTranscript($rawMessage);
        if ($followUp === '' || $history === [] || $this->isSmallTalkGreeting($followUp)) {
            return null;
        }

        $userTurns = [];
        $assistantTurns = [];
        foreach (array_reverse($history) as $entry) {
            if (($entry['role'] ?? '') === 'user' && count($userTurns) < 3) {
                $userTurns[] = trim((string) ($entry['content'] ?? ''));
            } elseif (($entry['role'] ?? '') === 'assistant' && count($assistantTurns) < 2) {
                $assistantTurns[] = trim((string) ($entry['content'] ?? ''));
            }
        }
        $prevUser = $userTurns[0] ?? '';
        if ($prevUser === '') {
            return null;
        }
        $prevLower = strtolower($this->stripEmojis($prevUser));

        // 1. Follow-up time/label for a previous alarm request (e.g. prev: "set alarm", now: "today 2:00 p.m.")
        if (preg_match('/\b(alarm|wake\s+me\s+up|eluppu)\b/i', $prevLower) === 1 &&
            preg_match('/\b\d{1,2}(?::\d{2})?\s*(?:a\.?\s*m\.?|p\.?\s*m\.?)?/i', $followUp) === 1) {
            $combined = $this->parseAlarmIntent("set alarm {$followUp}");
            if ($combined !== null) {
                return $combined;
            }
        }

        // 2. Follow-up to send a previously created Google Meet to WhatsApp (e.g. now: "send it to Mahaa" or "CSE group")
        if (preg_match('/\b(google\s+meet|gmeet|meet)\b/i', $prevLower) === 1) {
            $cleanFollow = $this->stripEmojis($followUp);
            if (preg_match('/\b(?:send|sent|share|whatsapp)\b.*?\b(?:to|with)\s+(.+)$/i', $cleanFollow, $m) === 1) {
                return $this->detectActionSingle("create google meet and send to {$m[1]} on whatsapp");
            }
            if (str_word_count($cleanFollow) <= 4 &&
                preg_match('/\b(approve|cancel|no|yes|stop)\b/i', $cleanFollow) !== 1) {
                return $this->detectActionSingle("create google meet and send to {$cleanFollow} on whatsapp");
            }
        }

        // 3. Follow-up message or recipient for a previous WhatsApp chat turn
        if (str_contains($prevLower, 'whatsapp')) {
            $prevWa = $this->parseWhatsAppIntent($this->stripEmojis($prevUser));
            $prevRecipient = is_array($prevWa) ? (string) ($prevWa['payload']['recipient'] ?? '') : '';
            if ($prevRecipient === '' && isset($assistantTurns[0]) &&
                preg_match('/(?:chat\s+(?:with|to)|to)\s+([a-z0-9+.\s_-]{2,30})/i', $this->stripEmojis($assistantTurns[0]), $am) === 1) {
                $prevRecipient = trim($am[1], " \t\n\r\0\x0B.,!?");
            }
            if ($prevRecipient !== '') {
                $msgText = preg_replace('/^(?:please\s+)?(?:say|saying|send|sent|message|msg|text|chat\s+to)\s+/i', '', $this->stripEmojis($followUp)) ?? $followUp;
                $msgText = trim($msgText, " \t\n\r\0\x0B\"'");
                if ($msgText !== '') {
                    return $this->parseWhatsAppIntent("send {$msgText} to {$prevRecipient} on whatsapp");
                }
            }
            if (str_word_count($followUp) <= 4) {
                $candidate = $this->parseWhatsAppIntent("whatsapp {$followUp}");
                if ($candidate !== null) {
                    return $candidate;
                }
            }
        }

        // 4. Follow-up date/time/title for a previous Calendar or Notes request
        // Guard against study/exam timetable conversations ("schedule the time table")
        // mis-triggering Android Calendar automation.
        $isTimetableChat = preg_match('/\b(?:time\s*table|timetable|study\s+plan|exam\s+schedule|exam\s+plan)\b/i', "{$prevLower} {$followUp}") === 1
            && preg_match('/\b(?:in\s+calendar|calendar\s+app|google\s+calendar|google\s+keep|keep\s+notes?)\b/i', "{$prevLower} {$followUp}") !== 1;
        if (!$isTimetableChat &&
            preg_match('/\b(?:calendar|meeting|event|appointment|google\s+keep|keep\s+notes?|notes?\s+app)\b/i', $prevLower) === 1 &&
            preg_match('/\b(today|tomorrow|title|am|pm|\d{1,2}:\d{2})\b/i', $followUp) === 1) {
            return $this->buildPhoneAppAutomationAction("{$prevUser} {$followUp}");
        }

        // 5. Follow-up contact name/number for a previous Call request
        if (preg_match('/^(?:please\s+)?(?:call|dial|ring)\b/i', $prevLower) === 1 &&
            str_word_count($followUp) <= 3 &&
            $this->isValidTarget($followUp)) {
            return $this->detectActionSingle("call {$followUp}");
        }

        return null;
    }

    private function detectActionSingle(string $rawMessage): ?array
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
            '/^(?:please\s+)?(?:open|go\s+to|navigate\s+to|switch\s+to|take\s+me\s+to|show)\s+(?:the\s+|my\s+)?(chat(?:\s+screen)?|voice(?:\s+(?:mode|orb|assistant))?|home(?:\s+screen)?|welcome(?:\s+screen)?|login(?:\s+page)?|sign\s*in|sign\s*up|register|history|saved\s+(?:tasks|actions)|(?:smart\s+(?:health\s+)?schedule|health\s+(?:&|and)?\s*wellness|health\s+schedule|bedtime\s+settings?)|(?:personal\s+info(?:rmation)?|profile|account\s+info|personal\s+details))$/i',
            '/^(chat|voice|home|login|sign\s*in|sign\s*up|history|profile|personal\s+info|smart\s+schedule|health\s+schedule)\s+(?:open\s+pannu|po|kaatu)$/i',
        ], $m)) {
            $target = strtolower(trim($m[1]));
            $routeInfo = match (true) {
                str_contains($target, 'schedule') || str_contains($target, 'wellness') || str_contains($target, 'bedtime') => ['route' => '/health-schedule', 'title' => 'Open Smart Schedule'],
                str_contains($target, 'chat') => ['route' => '/chat', 'title' => 'Open Chat'],
                str_contains($target, 'voice') => ['route' => '/voice', 'title' => 'Open Voice Mode'],
                str_contains($target, 'login') || str_contains($target, 'sign in') => ['route' => '/login', 'title' => 'Open Sign In'],
                str_contains($target, 'sign up') || str_contains($target, 'register') => ['route' => '/signup', 'title' => 'Open Sign Up'],
                str_contains($target, 'history') || str_contains($target, 'saved') => ['route' => 'open_history', 'title' => 'Show Saved Actions'],
                str_contains($target, 'profile') || str_contains($target, 'personal') || str_contains($target, 'account') => ['route' => '/profile', 'title' => 'Open Personal Info'],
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

        if (($healthScheduleAction = $this->parseHealthScheduleIntent($message)) !== null) {
            return $healthScheduleAction;
        }

        if (($alarmAction = $this->parseAlarmIntent($message)) !== null) {
            return $alarmAction;
        }

        if ($this->matchesAny($message, [
            '/^(?:please\s+)?(?:remind\s+me(?:\s+to)?|set\s+(?:a\s+)?reminder(?:\s+(?:to|for))?|add\s+(?:a\s+)?task(?:\s+to)?|save\s+(?:a\s+)?note(?:\s+that)?)\s+(.+)$/i',
            '/^(.+?)\s+(?:nyabagam\s+vai|reminder\s+set\s+pannu)$/i',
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
                'requires_approval' => true,
                'approval_status' => 'pending',
                'execution_status' => 'queued',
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

        $noEmojiMessage = $this->stripEmojis($message);

        if ($this->matchesAny($noEmojiMessage, [
            '/\b(?:copy|get|find|fetch|take|share|send)\s+(?:the\s+|my\s+)?([a-z0-9+._-]{2,35}(?:\s+[a-z0-9+._-]{2,20})?)(?:\'s)?\s+(?:contact(?:\s+number)?|phone(?:\s+number)?|number)\b.*?\b(?:send|share|copy|to|whatsapp|chat|sms)\b.*?\b(?:to|with|for|on)\s+([a-z0-9+._-]{2,35}(?:\s+[a-z0-9+._-]{2,20})?)(?:\s+(?:chat|on\s+whatsapp|in\s+whatsapp|whatsapp|sms|number))?$/i',
            '/\b(?:share|send)\s+(?:the\s+|my\s+)?([a-z0-9+._-]{2,35}(?:\s+[a-z0-9+._-]{2,20})?)(?:\'s)?\s+(?:contact(?:\s+number)?|phone(?:\s+number)?|number)\s+(?:to|with)\s+([a-z0-9+._-]{2,35}(?:\s+[a-z0-9+._-]{2,20})?)(?:\s+(?:chat|on\s+whatsapp|in\s+whatsapp|whatsapp|sms))?$/i',
            '/^([a-z0-9+._-]{2,35}(?:\s+[a-z0-9+._-]{2,20})?)\s+(?:contact|number)\s+(?:copy\s+panni|eduthu|share\s+panni)?\s*([a-z0-9+._-]{2,35}(?:\s+[a-z0-9+._-]{2,20})?)\s*(?:ku|kku)\s+(?:send\s+pannu|anupu|share\s+pannu)$/i',
        ], $m)) {
            $sourceContact = trim($m[1], " \t\n\r\0\x0B.,!?");
            $recipient = trim($m[2], " \t\n\r\0\x0B.,!?");
            $recipient = trim(preg_replace('/\b(?:on\s+whatsapp|in\s+whatsapp|whatsapp|chat|sms|number)\b/i', '', $recipient) ?? $recipient, " \t\n\r\0\x0B.,!?");
            $sourceContact = trim(preg_replace('/\b(?:the|my|copied|contact|phone|number)\b/i', '', $sourceContact) ?? $sourceContact, " \t\n\r\0\x0B.,!?");
            if ($this->isValidTarget($sourceContact) && $this->isValidTarget($recipient)) {
                $channel = str_contains(strtolower($noEmojiMessage), 'sms') ? 'sms' : 'whatsapp';
                return [
                    'name' => 'share_contact_number',
                    'title' => "Copy & Send {$sourceContact} Contact",
                    'subtitle' => "To {$recipient} via " . ucfirst($channel),
                    'payload' => [
                        'source_contact' => $sourceContact,
                        'recipient' => $recipient,
                        'channel' => $channel,
                    ],
                    'requires_approval' => true,
                    'approval_status' => 'pending',
                    'execution_status' => 'queued',
                ];
            }
        }

        if ($this->matchesAny($noEmojiMessage, [
            '/\b(?:google\s+meet|gmeet|meet\s+link)\b.*\b(?:whatsapp|send|sent|share)\b.*?\b(?:to|with)\s+(.+)$/i',
            '/\b(?:whatsapp|send|sent|share)\b.*\b(?:google\s+meet|gmeet|meet\s+link)\b.*?\b(?:to|with)\s+(.+)$/i',
            '/\b(?:google\s+meet|gmeet|meet\s+link)\b.*\b(?:share|send|sent)\b.*\bwhatsapp(?:\s+group)?(?:\s+(.+))?$/i',
            '/\b(?:share|send|sent)\b.*\bwhatsapp(?:\s+group)?.*\b(?:google\s+meet|gmeet|meet\s+link)\b(?:\s+(?:to|with)\s+(.+))?$/i',
        ], $m)) {
            $rawRecipient = trim($m[1] ?? '');
            $recipient = preg_replace('/\b(?:on\s+whatsapp|in\s+whatsapp|whatsapp\s+(?:person|group|chat)|whatsapp|specific\s+person|or\s+group|person|group|chat|please|automatically|automate\s+it|its\s+automate\s+it)\b/i', '', $rawRecipient) ?? $rawRecipient;
            $recipient = trim(preg_replace('/\s+/', ' ', $recipient) ?? $recipient, " \t\n\r\0\x0B.,!?");
            if (strlen($recipient) < 2) {
                $recipient = '';
            }
            return [
                'name' => 'gmeet_whatsapp_share',
                'title' => 'Create Google Meet & Share on WhatsApp',
                'subtitle' => $recipient !== '' ? "To {$recipient}" : 'Create link & open WhatsApp',
                'payload' => [
                    'recipient' => $recipient,
                    'target_app' => 'meet_whatsapp',
                    'package_name' => $this->resolveAndroidPackage('meet'),
                    'message_prefix' => 'Join my Google Meet: ',
                ],
                'requires_approval' => true,
                'approval_status' => 'pending',
                'execution_status' => 'queued',
            ];
        }

        if ($this->matchesAny($noEmojiMessage, [
            '/^(?:please\s+)?(?:start|create|join|open|launch|schedule|new)\s+(?:a\s+|an\s+|the\s+)?(?:google\s+meet|gmeet|video\s+meeting)\b(.*)$/i',
            '/^(?:google\s+meet|gmeet)(?:\s+(?:open\s+pannu|start\s+pannu|join\s+pannu|access))?$/i',
        ], $m)) {
            $tail = trim($m[1] ?? '');
            $meetUrl = 'https://meet.google.com/new';
            $hasExplicitCode = false;
            if (preg_match('/(https?:\/\/meet\.google\.com\/[^\s]+|[a-z]{3}-[a-z]{4}-[a-z]{3})/i', $tail, $urlMatch) === 1) {
                $rawMeet = $urlMatch[1];
                $meetUrl = str_starts_with(strtolower($rawMeet), 'http')
                    ? $rawMeet
                    : 'https://meet.google.com/' . strtolower($rawMeet);
                $hasExplicitCode = !str_ends_with(strtolower($meetUrl), '/new');
            }
            $wantsNew = !$hasExplicitCode && preg_match('/\b(start|create|new)\b/i', $noEmojiMessage) === 1;
            return [
                'name' => 'gmeet',
                'title' => $wantsNew ? 'Start Google Meet' : 'Open Google Meet',
                'subtitle' => $hasExplicitCode ? $meetUrl : 'Google Meet App',
                'payload' => [
                    'url' => $meetUrl,
                    'package_name' => $this->resolveAndroidPackage('meet'),
                    'target_app' => 'meet',
                    'create_new' => $wantsNew,
                    'has_explicit_url' => $hasExplicitCode,
                ],
                'requires_approval' => false,
                'approval_status' => 'approved',
                'execution_status' => 'queued',
            ];
        }

        if ($this->matchesAny($noEmojiMessage, [
            '/^(?:please\s+)?(?:back\s+to|return\s+to|open)\s+neo(?:\s+ai)?$/i',
        ], $m)) {
            return [
                'name' => 'navigate_app',
                'title' => 'Return to NEO AI',
                'subtitle' => 'Voice Assistant',
                'payload' => ['route' => '/voice-orb'],
                'requires_approval' => false,
                'approval_status' => 'approved',
                'execution_status' => 'queued',
            ];
        }

        if (!preg_match('/\b(?:exit|close|quit)\s+neo\b/i', $noEmojiMessage) &&
            $this->matchesAny($noEmojiMessage, [
                '/^(?:please\s+)?(?:exit|close|quit|leave)(?:\s+(?:the\s+|this\s+)?(?:app|tab|page|window|screen|whatsapp|instagram|facebook|youtube|chrome|telegram|gmail|messages|sms|contacts|settings|calendar|keep|notes|meet|[a-z0-9]{2,20}))?$/i',
                '/^(?:please\s+)?(?:come\s+out|veliya\s+va|veliya\s+po)$/i',
            ], $m)) {
            return [
                'name' => 'screen_ui_action',
                'title' => 'Exit Current App',
                'subtitle' => 'Return to home screen',
                'payload' => [
                    'command' => 'exit_app',
                    'steps' => [
                        ['action' => 'GLOBAL_HOME'],
                    ],
                ],
                'requires_approval' => false,
                'approval_status' => 'approved',
                'execution_status' => 'queued',
            ];
        }

        if ($this->matchesAny($noEmojiMessage, [
            '/^(?:please\s+)?continue(?:\s+to)?\s+(?:chat|message|msg|type|reply)(?:\s+(?:and\s+)?(?:send|sent|say|type|write))?(?:\s+(?:a\s+|an\s+|the\s+)?(?:message|msg|reply|text))?(?:\s*(?::|-)\s*|\s+)(.+)$/i',
            '/^(?:please\s+)?(?:on\s+this\s+(?:page|screen|chat|tab|app)|in\s+this\s+(?:page|screen|chat|tab|app)|here)\s+(?:send|sent|reply|type|write)(?:\s+(?:a\s+|an\s+|the\s+)?(?:message|msg|reply|text))?(?:\s*(?::|-)\s*|\s+)(.+)$/i',
            '/^(?:please\s+)?(?:send|sent|next)\s+(?:a\s+|this\s+|the\s+)?(?:message|msg|reply)(?:\s+(?:here|now))?(?:\s+(?:saying|that|:|-))?\s+(.+)$/i',
            '/^(?:please\s+)?(?:reply|type\s+and\s+send|write\s+and\s+send)\s+(.+)$/i',
        ], $m)) {
            $screenMsg = trim($m[1], " \t\n\r\0\x0B\"'");
            if ($screenMsg !== '' && preg_match('/^(?:to|with)\s+\S+/i', $screenMsg) !== 1) {
                return [
                    'name' => 'screen_ui_action',
                    'title' => 'Send Message on Screen',
                    'subtitle' => $screenMsg,
                    'payload' => [
                        'command' => 'send_on_screen',
                        'message' => $screenMsg,
                        'steps' => [
                            ['action' => 'INPUT_TEXT', 'label' => 'Message', 'value' => $screenMsg],
                            ['action' => 'WAIT_MS', 'ms' => 250],
                            ['action' => 'CLICK_TEXT', 'target' => 'Send'],
                        ],
                    ],
                    'requires_approval' => false,
                    'approval_status' => 'approved',
                    'execution_status' => 'queued',
                ];
            }
        }

        if (($waParsed = $this->parseWhatsAppIntent($noEmojiMessage)) !== null) {
            return $waParsed;
        }

        if ($this->matchesAny($noEmojiMessage, [
            '/^(?:please\s+)?(?:send\s+(?:an?\s+)?(?:sms|text|message)(?:\s+to)?|sms|text)\s+([^\s]+)(?:\s+(?:saying|that|:|-))?\s*(.*)$/i',
        ], $m)) {
            $recipient = trim($m[1]);
            $bodyText = trim($m[2] ?? '');
            $digits = preg_replace('/[^\d+]/', '', $recipient) ?? '';
            $url = $digits !== ''
                ? "sms:{$digits}" . ($bodyText !== '' ? '?body=' . rawurlencode($bodyText) : '')
                : 'sms:';

            return [
                'name' => 'send_sms',
                'title' => 'Send SMS Message',
                'subtitle' => $bodyText !== '' ? "To {$recipient}: {$bodyText}" : "Message {$recipient}",
                'payload' => [
                    'recipient' => $recipient,
                    'message' => $bodyText,
                    'channel' => 'sms',
                    'url' => $url,
                ],
                'requires_approval' => $bodyText !== '',
                'approval_status' => $bodyText !== '' ? 'pending' : 'approved',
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
            '/^(?:my\s+)?contacts?\s+(.+)$/i',
            '/^(?:show|find|search|open)\s+(.+?)\s+in\s+(?:my\s+|our\s+)?contacts?$/i',
            '/^(?:the\s+)?(.+?)\s+in\s+(?:my\s+|our\s+)?contacts?\s*(?:show\s+it|open)?$/i',
        ], $m)) {
            $contactQuery = trim($m[1], " \t\n\r\0\x0B.!?");
            if ($this->isValidTarget($contactQuery)) {
                return [
                    'name' => 'open_phone_app',
                    'title' => 'Open Contacts',
                    'subtitle' => $contactQuery,
                    'payload' => [
                        'target_app' => 'contacts',
                        'package_name' => $this->resolveAndroidPackage('contacts'),
                        'query' => $contactQuery,
                    ],
                    'requires_approval' => false,
                    'approval_status' => 'approved',
                    'execution_status' => 'queued',
                ];
            }
        }

        if ($this->matchesAny($noEmojiMessage, [
            '/^(?:please\s+)?(?:switch\s+to|enable|turn\s+on|set)\s+(dark|light)\s+(?:mode|theme)$/i',
            '/^(dark|light)\s+(?:mode|theme)$/i',
        ], $m)) {
            $theme = strtolower(trim($m[1]));
            return [
                'name' => 'navigate_app',
                'title' => 'Switch to ' . ucfirst($theme) . ' Theme',
                'subtitle' => 'App theme',
                'payload' => ['route' => 'toggle_theme', 'theme' => $theme],
                'requires_approval' => false,
                'approval_status' => 'approved',
                'execution_status' => 'queued',
            ];
        }

        if ($this->matchesAny($noEmojiMessage, [
            '/^(?:please\s+)?(scroll\s+down|scroll\s+up|swipe\s+left|swipe\s+right|go\s+down|go\s+up|go\s+back|press\s+back|back\s+page|previous\s+page|go\s+home|press\s+home|home\s+screen|recent\s+apps|open\s+recents|open\s+notifications|show\s+notifications|paste(?:\s+(?:here|copied|clipboard))?)$/i',
        ], $m)) {
            $cmd = strtolower(trim($m[1]));
            $steps = match (true) {
                str_contains($cmd, 'down') => [['action' => 'SCROLL', 'direction' => 'DOWN']],
                str_contains($cmd, 'up') => [['action' => 'SCROLL', 'direction' => 'UP']],
                str_contains($cmd, 'left') => [['action' => 'SCROLL', 'direction' => 'LEFT']],
                str_contains($cmd, 'right') => [['action' => 'SCROLL', 'direction' => 'RIGHT']],
                str_contains($cmd, 'back') || str_contains($cmd, 'previous') => [['action' => 'GLOBAL_BACK']],
                str_contains($cmd, 'home') => [['action' => 'GLOBAL_HOME']],
                str_contains($cmd, 'recent') => [['action' => 'GLOBAL_RECENTS']],
                str_contains($cmd, 'notification') => [['action' => 'GLOBAL_NOTIFICATIONS']],
                default => [['action' => 'PASTE_CLIPBOARD']],
            };
            return [
                'name' => 'screen_ui_action',
                'title' => 'Screen Action: ' . ucwords($cmd),
                'subtitle' => 'Automate current screen',
                'payload' => [
                    'command' => $cmd,
                    'steps' => $steps,
                ],
                'requires_approval' => false,
                'approval_status' => 'approved',
                'execution_status' => 'queued',
            ];
        }

        if ($this->matchesAny($noEmojiMessage, [
            '/^(?:please\s+)?(?:click|tap|press|select)\s+(?:on\s+|the\s+)?(.+)$/i',
            '/^(?:please\s+)?(?:type|enter|write)\s+(.+?)\s+(?:in|into)\s+(.+)$/i',
            '/^(?:please\s+)?(?:type|enter|write)\s+(.+)$/i',
        ], $m)) {
            $lowerMsg = strtolower($noEmojiMessage);
            if (preg_match('/^(?:please\s+)?(?:click|tap|press|select)\s+(?:on\s+|the\s+)?(.+)$/i', $noEmojiMessage, $cm) === 1) {
                $targetBtn = trim($cm[1], " \t\n\r\0\x0B.,!?");
                if ($this->isValidTarget($targetBtn) && !in_array(strtolower($targetBtn), ['approve', 'cancel'], true)) {
                    return [
                        'name' => 'screen_ui_action',
                        'title' => "Tap \"{$targetBtn}\"",
                        'subtitle' => 'Click element on active screen',
                        'payload' => [
                            'steps' => [
                                ['action' => 'CLICK_TEXT', 'target' => $targetBtn],
                            ],
                        ],
                        'requires_approval' => false,
                        'approval_status' => 'approved',
                        'execution_status' => 'queued',
                    ];
                }
            } elseif (preg_match('/^(?:please\s+)?(?:type|enter|write)\s+(.+?)\s+(?:in|into)\s+(.+)$/i', $noEmojiMessage, $tm) === 1) {
                $value = trim($tm[1]);
                $field = trim($tm[2], " \t\n\r\0\x0B.,!?");
                return [
                    'name' => 'screen_ui_action',
                    'title' => "Type into {$field}",
                    'subtitle' => $value,
                    'payload' => [
                        'steps' => [
                            ['action' => 'INPUT_TEXT', 'label' => $field, 'value' => $value],
                        ],
                    ],
                    'requires_approval' => false,
                    'approval_status' => 'approved',
                    'execution_status' => 'queued',
                ];
            } elseif (str_starts_with($lowerMsg, 'type ') || str_starts_with($lowerMsg, 'enter ') || str_starts_with($lowerMsg, 'write ')) {
                $value = trim($m[1]);
                return [
                    'name' => 'screen_ui_action',
                    'title' => 'Type Text on Screen',
                    'subtitle' => $value,
                    'payload' => [
                        'steps' => [
                            ['action' => 'INPUT_TEXT', 'label' => '', 'value' => $value],
                        ],
                    ],
                    'requires_approval' => false,
                    'approval_status' => 'approved',
                    'execution_status' => 'queued',
                ];
            }
        }

        if ($this->matchesAny($noEmojiMessage, [
            '/^(?:please\s+)?(?:open|launch|go\s+to)\s+(?:the\s+|my\s+)?([a-z0-9\s]{2,25}?)\s+(?:and|then)\s+(search|find|click|tap|press|open)\s+(.+)$/i',
        ], $m)) {
            $appTarget = strtolower(trim($m[1]));
            $verb = strtolower(trim($m[2]));
            $subTarget = trim($m[3], " \t\n\r\0\x0B.,!?");
            $androidPkg = $this->resolveAndroidPackage($appTarget);
            if ($appTarget !== '' && $subTarget !== '' && !in_array($appTarget, ['whatsapp'], true)) {
                $steps = ($verb === 'search' || $verb === 'find')
                    ? [
                        ['action' => 'OPEN_APP', 'package_name' => $androidPkg !== '' ? $androidPkg : $appTarget],
                        ['action' => 'WAIT_MS', 'ms' => 700],
                        ['action' => 'CLICK_TEXT', 'target' => 'Search', 'optional' => true],
                        ['action' => 'WAIT_MS', 'ms' => 450],
                        ['action' => 'INPUT_TEXT', 'label' => 'Search', 'value' => $subTarget],
                    ]
                    : [
                        ['action' => 'OPEN_APP', 'package_name' => $androidPkg !== '' ? $androidPkg : $appTarget],
                        ['action' => 'WAIT_MS', 'ms' => 900],
                        ['action' => 'CLICK_TEXT', 'target' => $subTarget],
                    ];
                return [
                    'name' => 'PHONE_APP_AUTOMATION',
                    'title' => ucwords($appTarget) . ' • ' . ucfirst($verb) . " {$subTarget}",
                    'subtitle' => "Open {$appTarget} and {$verb} {$subTarget}",
                    'payload' => [
                        'type' => 'PHONE_APP_AUTOMATION',
                        'target_app' => $appTarget,
                        'package_name' => $androidPkg,
                        'fields' => ['target' => $subTarget],
                        'steps' => $steps,
                    ],
                    'requires_approval' => true,
                    'approval_status' => 'pending',
                    'execution_status' => 'queued',
                ];
            }
        }

        if ($this->matchesAny($message, [
            '/^(?:please\s+)?(?:open|launch|start|visit|go\s+to)\s+(?:to\s+|the\s+|my\s+|app\s+)?(.+)$/i',
            '/^(.+?)\s+open\s+pannu$/i',
        ], $m)) {
            $isGoTo = preg_match('/^(?:please\s+)?go\s+to\b/i', $message) === 1;
            $target = strtolower(trim($m[1], " \t\n\r\0\x0B.!?"));
            $target = preg_replace('/^(?:my|the)\s+/i', '', $target) ?? $target;
            $target = preg_replace('/\s+(?:app|application|website|site|page|chats?|window|screen)$/i', '', $target) ?? $target;
            $target = trim($target);

            // Handle phrases like "whatsapp go to maha chat" -> extract "whatsapp".
            $appCandidate = $target;
            if (preg_match('/^([a-z0-9\s]+?)\s+(?:go\s+to|and|to|for)\s+.+$/i', $target, $splitMatch) === 1) {
                $prefix = trim($splitMatch[1]);
                if ($this->resolveAndroidPackage($prefix) !== '' || isset(self::KNOWN_APP_URLS[$prefix])) {
                    $appCandidate = $prefix;
                }
            }

            $androidPkg = $this->resolveAndroidPackage($appCandidate);
            $knownWeb = self::KNOWN_APP_URLS[$appCandidate] ?? null;

            if ($androidPkg !== '' || $knownWeb !== null) {
                return [
                    'name' => 'open_phone_app',
                    'title' => $knownWeb['title'] ?? ('Open ' . ucwords($appCandidate)),
                    'subtitle' => $knownWeb['url'] ?? ucwords($appCandidate),
                    'payload' => array_filter([
                        'target_app' => $appCandidate,
                        'package_name' => $androidPkg,
                        'url' => $knownWeb['url'] ?? null,
                        'target' => $appCandidate,
                    ], static fn ($v): bool => $v !== null && $v !== ''),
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

            // Allow opening any arbitrary installed phone app by name (e.g. "open calculator", "open bgmi").
            if (!$isGoTo && $this->isValidTarget($target) && str_word_count($target) <= 3) {
                return [
                    'name' => 'open_phone_app',
                    'title' => 'Open ' . ucwords($target),
                    'subtitle' => $target,
                    'payload' => [
                        'target_app' => $target,
                        'package_name' => '',
                        'url' => 'https://www.google.com/search?q=' . rawurlencode($target),
                    ],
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
            foreach ($steps as $step) {
                if (is_array($step) && isset($step['value']) && is_string($step['value'])) {
                    if (str_contains($step['value'], 'User message:') || str_contains($step['value'], '[[ACTION:')) {
                        return null;
                    }
                }
            }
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
        string $effectiveLang = 'en-IN',
        string $personalContext = '',
        ?string $profileCapture = null,
        string $documentContext = ''
    ): string {
        $langInstruction = match ($effectiveLang) {
            'ta-IN' => 'Reply in Tamil.',
            'ml-IN' => 'Reply in Malayalam.',
            'te-IN' => 'Reply in Telugu.',
            'hi-IN' => 'Reply in Hindi.',
            'tanglish' => 'Reply in Tanglish.',
            default => 'Always reply strictly in clear English.',
        };

        $contextPrefix = $personalContext !== ''
            ? "Authenticated User Personal Info (from MySQL Database): {$personalContext}\n"
            : '';

        if ($profileCapture !== null) {
            return $contextPrefix
                . "User message: \"{$userMessage}\"\n"
                . "Database Update Completed: {$profileCapture}\n"
                . "{$langInstruction} Confirm clearly in 1 short spoken sentence that this personal info was saved to their database profile.";
        }

        if ($action === null) {
            if ($documentContext !== '') {
                return "Attached Document Content:\n{$documentContext}\n\n"
                    . "User Request: \"{$userMessage}\"\n"
                    . "{$langInstruction} Read the Attached Document Content above carefully and answer or summarize ONLY using the actual document details (no guesses or saying you cannot read documents). Keep the summary clear, structured, and accurate in 3-6 sentences.";
            }
            if ($personalContext !== '') {
                return $contextPrefix
                    . "Question: \"{$userMessage}\"\n"
                    . "{$langInstruction} Answer using the user profile above concisely in 1-2 clear sentences without markdown or raw tags.";
            }
            // Send clean raw user text for normal conversation turns without injecting profile/system metadata.
            return $userMessage;
        }

        $name = (string) ($action['name'] ?? '');
        $subtitle = (string) ($action['subtitle'] ?? '');

        if ($name === 'list_reminders') {
            if ($recentReminders === []) {
                return $contextPrefix . "User asked: \"{$userMessage}\". Database result: 0 reminders saved right now. {$langInstruction} Reply in 1 short spoken sentence saying no reminders are saved yet.";
            }
            $titles = [];
            foreach (array_slice($recentReminders, 0, 5) as $item) {
                $task = $item['payload']['task'] ?? null;
                if (is_string($task) && $task !== '') {
                    $titles[] = $task;
                }
            }
            $joined = implode('; ', $titles);
            return $contextPrefix . "User asked: \"{$userMessage}\". Saved reminders from database: {$joined}. {$langInstruction} Read these reminders concisely in 1-2 short spoken sentences without markdown bullets.";
        }

        $approvalNote = !empty($action['requires_approval'])
            ? 'Ask the user to tap Approve & Run to continue.'
            : 'Confirm it is ready/done.';

        return $contextPrefix . "User command: \"{$userMessage}\". Tool action: {$name} ({$subtitle}). {$approvalNote} {$langInstruction} Respond naturally in 1-2 short spoken sentences without markdown, JSON, or emojis.";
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
            'set_alarm' => 'Alarm ready for ' . ($action['subtitle'] ?? 'your selected time') . '. Say Approve to set it.',
            'health_schedule' => 'Prepared Smart Schedule: ' . ($action['subtitle'] ?? 'Health schedule') . '. Tap Approve to save and activate.',
            'gmeet' => 'Google Meet is ready. Say Approve to open.',
            'gmeet_schedule' => 'Prepared Google Meet schedule (' . ($action['subtitle'] ?? 'Meeting') . '). Tap Approve & Run to schedule.',
            'gmeet_whatsapp_share' => 'Ready to create a Google Meet link and share it on WhatsApp. Say Approve to run.',
            'open_phone_app' => 'Opening ' . ($action['payload']['target_app'] ?? 'app') . '.',
            'share_contact_number' => 'Ready to copy ' . ($action['payload']['source_contact'] ?? 'contact') . ' number and send to ' . ($action['payload']['recipient'] ?? 'recipient') . '. Say Approve to send.',
            'screen_ui_action' => match ($action['payload']['command'] ?? '') {
                'send_on_screen' => 'Sent ' . ($action['payload']['message'] ?? 'message') . '.',
                'exit_app' => 'Exited.',
                default => 'Running ' . ($action['title'] ?? 'screen automation') . '.',
            },
            'call_phone' => 'Ready to call ' . ($action['payload']['recipient'] ?? '') . '. Please tap Approve to dial.',
            'send_sms' => 'Prepared your message to ' . ($action['payload']['recipient'] ?? '') . '. Tap Approve to send.',
            'trigger_webhook' => !empty($action['payload']['webhook_url'])
                ? 'Webhook automation ready. Tap Approve to execute.'
                : 'That webhook is not in the allowed backend allowlist.',
            default => 'Action ready.',
        };
    }

    /**
     * Resolves intent/profile shortcuts or prepares grounded model prompt & language for SSE streaming.
     *
     * @param array<int, array{role: string, content: string}> $history
     * @return array{
     *   direct_turn: ?array{
     *     reply: string,
     *     spoken_reply: string,
     *     detected_lang: string,
     *     action: ?array<string, mixed>,
     *     requires_approval: bool,
     *     audio_base64: ?string
     *   },
     *   prompt_for_model: string,
     *   clean_history: array<int, array{role: string, content: string}>,
     *   effective_lang: string
     * }
     */
    public function prepareStreamContext(
        string $message,
        array $history = [],
        string $preferredLang = 'auto',
        ?int $userId = null,
        string $documentContext = ''
    ): array {
        $effectiveLang = $this->resolveLanguagePreference($message, $preferredLang);
        if ($documentContext === '') {
            $gmeetClarification = $this->resolveGmeetScheduleClarification($message, $history, $effectiveLang);
            if ($gmeetClarification !== null) {
                return [
                    'direct_turn' => [
                        'reply' => $gmeetClarification,
                        'spoken_reply' => $this->toSpokenText($gmeetClarification),
                        'detected_lang' => $effectiveLang,
                        'action' => null,
                        'requires_approval' => false,
                        'audio_base64' => null,
                    ],
                    'prompt_for_model' => $message,
                    'clean_history' => [],
                    'effective_lang' => $effectiveLang,
                ];
            }
        }

        $action = $this->detectAction($message, $history);
        $recentReminders = [];

        if ($action !== null && $action['name'] === 'list_reminders') {
            $recentReminders = $this->listRecentActions($userId, 8, 'create_reminder');
            $action['payload']['items'] = $recentReminders;
        }

        $profileService = new ProfileService();
        $profileCapture = ($userId !== null && $action === null)
            ? $profileService->tryCapturePersonalInfoFromMessage($userId, $message)
            : null;
        $isExplicitProfileQuery = $action === null
            && $documentContext === ''
            && $userId !== null
            && $this->isPersonalInfoQuery($message);
        $includeDbStats = $isExplicitProfileQuery && $this->isStatsQuery($message);
        $personalContext = $isExplicitProfileQuery
            ? $profileService->buildPromptContext($userId, $includeDbStats)
            : '';

        $finalizeDirect = function (string $replyText) use ($action, $effectiveLang, $userId, $recentReminders): array {
            $resolvedAction = $action;
            if ($resolvedAction !== null) {
                $immediateSafeActions = [
                    'list_reminders', 'screen_ui_action', 'navigate_app',
                    'open_phone_app', 'open_url', 'open_maps', 'open_youtube', 'web_search',
                ];
                if (!in_array($resolvedAction['name'], $immediateSafeActions, true)) {
                    $resolvedAction['requires_approval'] = true;
                    if (($resolvedAction['approval_status'] ?? '') === '' || $resolvedAction['approval_status'] === 'approved') {
                        $resolvedAction['approval_status'] = 'pending';
                    }
                    if (($resolvedAction['execution_status'] ?? '') === 'succeeded') {
                        $resolvedAction['execution_status'] = 'queued';
                    }
                }
                $actionId = $this->persistAction($userId, $resolvedAction);
                if ($actionId !== null) {
                    $resolvedAction['id'] = $actionId;
                }
            }
            $cleanSpoken = $this->toSpokenText($replyText);
            return [
                'reply' => $this->toDisplayMarkdown($replyText),
                'spoken_reply' => $cleanSpoken,
                'detected_lang' => $effectiveLang,
                'action' => $resolvedAction,
                'requires_approval' => $resolvedAction !== null ? !empty($resolvedAction['requires_approval']) : false,
                'audio_base64' => null,
            ];
        };

        if ($profileCapture !== null) {
            return [
                'direct_turn' => $finalizeDirect($profileCapture),
                'prompt_for_model' => $message,
                'clean_history' => [],
                'effective_lang' => $effectiveLang,
            ];
        }

        if ($action !== null && $action['name'] !== 'list_reminders' && $effectiveLang === 'en-IN') {
            return [
                'direct_turn' => $finalizeDirect($this->buildFallbackReply($action, $recentReminders)),
                'prompt_for_model' => $message,
                'clean_history' => [],
                'effective_lang' => $effectiveLang,
            ];
        }

        if ($isExplicitProfileQuery && $personalContext !== '' && $effectiveLang === 'en-IN') {
            return [
                'direct_turn' => $finalizeDirect($this->buildPersonalInfoReply($profileService, $userId, $message, $includeDbStats)),
                'prompt_for_model' => $message,
                'clean_history' => [],
                'effective_lang' => $effectiveLang,
            ];
        }

        // For non-English automation commands, use the non-streaming path cleanly so remote actions/tags resolve safely.
        if ($action !== null) {
            return [
                'direct_turn' => null,
                'prompt_for_model' => $this->buildModelPrompt($message, $action, $recentReminders, $effectiveLang, $personalContext, null, $documentContext),
                'clean_history' => $this->normalizeHistory($history),
                'effective_lang' => $effectiveLang,
                'force_non_streaming' => true,
            ];
        }

        return [
            'direct_turn' => null,
            'prompt_for_model' => $this->buildModelPrompt($message, null, [], $effectiveLang, $personalContext, null, $documentContext),
            'clean_history' => $this->normalizeHistory($history),
            'effective_lang' => $effectiveLang,
            'force_non_streaming' => false,
        ];
    }

    /**
     * Cleans thinking/action/JSON wrappers while preserving Markdown headings,
     * bullet lists, tables, line breaks, and fenced code blocks for chat bubbles.
     */
    public function toDisplayMarkdown(string $text): string
    {
        $clean = trim($text);
        if ($clean !== '' && str_starts_with($clean, '{')) {
            try {
                $decoded = json_decode($clean, true, 16, JSON_THROW_ON_ERROR);
                if (is_array($decoded)) {
                    foreach (['reply', 'spoken_reply', 'message', 'text'] as $key) {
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
        $clean = preg_replace('/<think>[\s\S]*$/iu', '', $clean) ?? $clean;
        $clean = preg_replace('/\[\[ACTION:\s*\{.*?\}\s*\]\]/is', '', $clean) ?? $clean;
        $clean = preg_replace('/\[\[ACTION:[\s\S]*$/i', '', $clean) ?? $clean;
        $clean = preg_replace('/^\s*"?(?:spoken_reply|reply)"?\s*:\s*/iu', '', $clean) ?? $clean;
        $clean = preg_replace('/[ \t]+(?:en-IN|en-US|ta-IN|ml-IN|te-IN|hi-IN)\s*$/u', '', $clean) ?? $clean;
        $clean = str_replace(["\r\n", "\r"], "\n", $clean);
        $clean = preg_replace("/\n{3,}/", "\n\n", $clean) ?? $clean;
        return trim($clean, " \t\n\r\0\x0B\"");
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
        $clean = preg_replace('/<think>[\s\S]*$/iu', '', $clean) ?? $clean;
        $clean = preg_replace('/\[\[ACTION:\s*\{.*?\}\s*\]\]/is', '', $clean) ?? $clean;
        $clean = preg_replace('/\[\[ACTION:[\s\S]*$/i', '', $clean) ?? $clean;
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

        if (!CaBundle::isAllowedTunnelUrl($cleanUrl)) {
            return [
                'ok' => false,
                'status' => 422,
                'message' => 'Only https://*.trycloudflare.com, https://*.loca.lt, ngrok, or local inference URLs are allowed.',
            ];
        }

        $httpCode = 0;
        $curlErr = '';
        $raw = '';
        foreach (['/health', '/', '/openapi.json'] as $healthPath) {
            $response = HttpClient::request(
                'GET',
                $cleanUrl . $healthPath,
                null,
                ['Accept: application/json', 'Bypass-Tunnel-Reminder: true'],
                6,
                10
            );
            $raw = $response['body'];
            $httpCode = $response['statusCode'];
            $curlErr = $response['error'];

            if ($curlErr === '' && $httpCode >= 200 && $httpCode < 300) {
                break;
            }
            if ($httpCode !== 404) {
                break;
            }
        }

        if ($curlErr !== '' || $httpCode < 200 || $httpCode >= 300) {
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

        $body = json_encode(['source' => 'neo_ai_agent', 'payload' => $payload]) ?: '{}';
        $response = HttpClient::request(
            'POST',
            $url,
            $body,
            ['Content-Type: application/json', 'Accept: application/json'],
            5,
            15
        );
        $status = $response['statusCode'];
        $error = $response['error'];

        if ($error !== '' || $status < 200 || $status >= 300) {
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
        if (preg_match('/\b(?:translate\s+(?:to|into)|switch\s+(?:to|into)|reply\s+in|speak\s+in|talk\s+in|answer\s+in|chat\s+in|respond\s+in|in)\s+(english|tamil|tanglish|malayalam|telugu|hindi)\b/i', $message, $m) === 1) {
            return match (strtolower($m[1])) {
                'english' => 'en-IN',
                'tamil' => 'ta-IN',
                'malayalam' => 'ml-IN',
                'telugu' => 'te-IN',
                'hindi' => 'hi-IN',
                'tanglish' => 'tanglish',
                default => 'en-IN',
            };
        }

        if (preg_match('/(?:ஆங்கிலம்|இங்கிலீஷ்|इंग्लिश|अंग्रेजी|ఇంగ్లీష్|ഇംഗ്ലീഷ്)/u', $message) === 1) {
            return 'en-IN';
        }
        if (preg_match('/(?:தமிழ்|தமிழில்|तमिल|తమిళం|തമിഴ്)/u', $message) === 1) {
            return 'ta-IN';
        }
        if (preg_match('/(?:हिन्दी|हिंदी|ஹிந்தி|இந்தி|హిందీ|ഹിന്ദി)/u', $message) === 1) {
            return 'hi-IN';
        }
        if (preg_match('/(?:తెలుగు|தெலுங்கு|तेलुगु|തെലുങ്ക്)/u', $message) === 1) {
            return 'te-IN';
        }
        if (preg_match('/(?:മലയാളം|மலையாளம்|मलयालम|మలయాళం)/u', $message) === 1) {
            return 'ml-IN';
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

        if (preg_match('/\b(?:tamil\s+la(?:\s+(?:pesu|sollu))?|nalla\s+iruk[a-z]*|nallairuk[a-z]*|epdi\s+iruk[a-z]*|eppadi\s+iruk[a-z]*|enna\s+pan[dr][a-z]*|saptiy[a-z]*|saptingal[a-z]*|sollunga|nallark[a-z]*)\b/i', $message) === 1) {
            return 'tanglish';
        }
        if (preg_match('/\b(?:hindi\s+(?:me|mein)(?:\s+(?:bolo|batao))?|kaise\s+ho|kya\s+haal(?:\s+hai)?|bataiye)\b/i', $message) === 1) {
            return 'hi-IN';
        }
        if (preg_match('/\b(?:telugu\s+lo(?:\s+(?:cheppu|matladu))?|ela\s+unnaru|bagunnara)\b/i', $message) === 1) {
            return 'te-IN';
        }
        if (preg_match('/\b(?:malayalamil(?:\s+parayu)?|engane\s+und|sukhamano)\b/i', $message) === 1) {
            return 'ml-IN';
        }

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

    /**
     * Checks whether the current message starts or answers a multi-turn Google Meet schedule flow
     * and returns the clarifying question when time and/or description is still missing.
     *
     * @param array<int, array{role: string, content: string}> $history
     */
    private function resolveGmeetScheduleClarification(
        string $message,
        array $history,
        string $effectiveLang
    ): ?string {
        $state = $this->analyzeGmeetScheduleConversation($message, $history);
        if ($state === null) {
            return null;
        }

        if (!empty($state['cancelled'])) {
            return match ($effectiveLang) {
                'ta-IN' => 'சரி, Google Meet schedule செய்வதை ரத்து செய்தேன்.',
                'tanglish' => 'Okay, Google Meet schedule pannuratha cancel panniten.',
                default => 'Okay, cancelled scheduling Google Meet.',
            };
        }

        $missingTime = !empty($state['missing_time']);
        $missingDesc = !empty($state['missing_description']);
        if (!$missingTime && !$missingDesc) {
            return null;
        }

        $dateStr = trim((string) ($state['date'] ?? ''));
        $timeStr = trim((string) ($state['time'] ?? ''));
        $descStr = trim((string) ($state['description'] ?? ''));
        $whenLabel = trim(($dateStr !== '' ? "{$dateStr} " : '') . $timeStr);

        if ($missingTime && $missingDesc) {
            return match ($effectiveLang) {
                'ta-IN' => 'Google Meet எந்த நேரத்திற்கு schedule செய்ய வேண்டும் (உதா: today 5:00 PM அல்லது tomorrow 10:00 AM), மற்றும் அதன் description என்ன சேர்க்க வேண்டும்?',
                'tanglish' => 'Google Meet entha time-ku schedule pannanum (e.g., today 5:00 PM / tomorrow 10:00 AM), and description enna podanum?',
                default => 'What time should I schedule the Google Meet for (e.g., today 5:00 PM or tomorrow 10:00 AM), and what description should I add?',
            };
        }

        if ($missingDesc) {
            return match ($effectiveLang) {
                'ta-IN' => "சரி, {$whenLabel}-க்கு அமைக்கலாம். இந்த Google Meet-க்கான description என்ன சேர்க்க வேண்டும்?",
                'tanglish' => "Okay, {$whenLabel}-ku set pannidalam. Intha Google Meet-oda description enna podanum?",
                default => "Got it — {$whenLabel}. What description should I add for this Google Meet?",
            };
        }

        return match ($effectiveLang) {
            'ta-IN' => "சரி, description \"{$descStr}\" குறித்தேன். எந்த தேதி மற்றும் நேரத்திற்கு Google Meet schedule செய்ய வேண்டும்?",
            'tanglish' => "Okay, description \"{$descStr}\" note panniten. Entha time-ku Google Meet schedule pannanum?",
            default => "Got it — description: \"{$descStr}\". What date and time should I schedule this Google Meet for?",
        };
    }

    /**
     * Collects date, time, description, and optional recipient across turns for Google Meet scheduling.
     *
     * @param array<int, array{role: string, content: string}> $history
     * @return array<string, mixed>|null
     */
    private function analyzeGmeetScheduleConversation(string $rawMessage, array $history): ?array
    {
        $message = $this->normalizeVoiceTranscript($this->stripEmojis($rawMessage));
        if ($message === '' || $this->isSmallTalkGreeting($message)) {
            return null;
        }

        $isDirectScheduleTrigger = $this->isGmeetScheduleTrigger($message);
        $lastAssistant = '';
        foreach (array_reverse($history) as $entry) {
            if (($entry['role'] ?? '') === 'assistant') {
                $lastAssistant = strtolower(trim((string) ($entry['content'] ?? '')));
                break;
            }
        }

        $inPendingGmeetPrompt = $lastAssistant !== ''
            && str_contains($lastAssistant, 'google meet')
            && preg_match('/(?:what\s+(?:date\s+and\s+)?time|entha\s+time|எந்த\s+நேர|what\s+description|description\s+enna|description\s+என்ன|description\s+should)/iu', $lastAssistant) === 1;

        if (!$isDirectScheduleTrigger && !$inPendingGmeetPrompt) {
            return null;
        }

        if ($inPendingGmeetPrompt && !$isDirectScheduleTrigger) {
            if (preg_match('/^(?:cancel|stop|never\s*mind|no|abort|vendam|வேண்டாம்)$/i', $message) === 1) {
                return ['cancelled' => true];
            }
            // Release flow cleanly if user switches to a completely unrelated device command.
            $otherDirect = $this->detectActionSingle($message);
            if ($otherDirect !== null && !in_array($otherDirect['name'] ?? '', ['gmeet', 'gmeet_schedule', 'PHONE_APP_AUTOMATION'], true)) {
                return null;
            }
        }

        $relevantUserTurns = [];
        if ($isDirectScheduleTrigger) {
            $relevantUserTurns = [$message];
        } else {
            // Walk backward from recent history until we hit the originating "schedule google meet" turn.
            $collectedReverse = [$message];
            $foundOrigin = false;
            for ($i = count($history) - 1; $i >= 0; $i--) {
                $entry = $history[$i];
                if (($entry['role'] ?? '') !== 'user') {
                    continue;
                }
                $turnText = $this->normalizeVoiceTranscript($this->stripEmojis((string) ($entry['content'] ?? '')));
                if ($turnText === '') {
                    continue;
                }
                $collectedReverse[] = $turnText;
                if ($this->isGmeetScheduleTrigger($turnText)) {
                    $foundOrigin = true;
                    break;
                }
                if (count($collectedReverse) >= 5) {
                    break;
                }
            }
            if (!$foundOrigin) {
                return null;
            }
            $relevantUserTurns = array_reverse($collectedReverse);
        }

        $date = '';
        $time = '';
        $description = '';
        $recipient = '';

        $expectedField = '';
        if ($inPendingGmeetPrompt) {
            $askedTime = preg_match('/(?:what\s+(?:date\s+and\s+)?time|entha\s+time|எந்த\s+நேர)/iu', $lastAssistant) === 1;
            $askedDesc = preg_match('/(?:what\s+description|description\s+enna|description\s+என்ன|description\s+should)/iu', $lastAssistant) === 1;
            if ($askedTime && !$askedDesc) {
                $expectedField = 'time';
            } elseif ($askedDesc && !$askedTime) {
                $expectedField = 'description';
            }
        }

        $lastIndex = count($relevantUserTurns) - 1;
        foreach ($relevantUserTurns as $idx => $turnText) {
            $isOriginTurn = $idx === 0 && $this->isGmeetScheduleTrigger($turnText);
            $allowBareTime = ($idx === $lastIndex && $expectedField === 'time');
            $allowImplicitDesc = !$isOriginTurn;

            $parsed = $this->extractGmeetTurnFields(
                $turnText,
                allowBareTime: $allowBareTime,
                allowImplicitDescription: $allowImplicitDesc
            );
            if ($parsed['date'] !== '') {
                $date = $parsed['date'];
            }
            if ($parsed['time'] !== '') {
                $time = $parsed['time'];
            }
            if ($parsed['description'] !== '') {
                $description = $parsed['description'];
            }
            if ($parsed['recipient'] !== '') {
                $recipient = $parsed['recipient'];
            }
        }

        if ($time !== '' && $date === '') {
            $date = 'today';
        }

        return [
            'cancelled' => false,
            'date' => $date,
            'time' => $time,
            'description' => $description,
            'recipient' => $recipient,
            'missing_time' => $time === '',
            'missing_description' => $description === '',
        ];
    }

    private function isGmeetScheduleTrigger(string $message): bool
    {
        if (preg_match('/https?:\/\/meet\.google\.com\/[a-z]{3}-[a-z]{4}-[a-z]{3}/i', $message) === 1) {
            return false;
        }
        return preg_match('/\b(?:schedule|book|plan|fix|arrange|set(?:\s+up)?)\b.*\b(?:google\s+meet|gmeet)\b/i', $message) === 1
            || preg_match('/\b(?:google\s+meet|gmeet)\b.*\b(?:schedule(?:\s+pannu)?|book|plan|fix|arrange)\b/i', $message) === 1;
    }

    /**
     * Extracts date, time, description, and optional WhatsApp recipient from a single turn.
     *
     * @return array{date: string, time: string, description: string, recipient: string}
     */
    private function extractGmeetTurnFields(
        string $text,
        bool $allowBareTime = false,
        bool $allowImplicitDescription = false
    ): array {
        $date = '';
        $time = '';
        $description = '';
        $recipient = '';

        $working = trim($text);

        if (preg_match('/\b(?:whatsapp|send|sent|share)\b.*?\b(?:to|with)\s+([a-z0-9+.\s_-]{2,35})$/i', $working, $recMatch) === 1) {
            $candRec = trim(preg_replace('/\b(?:on\s+whatsapp|in\s+whatsapp|whatsapp)\b/i', '', $recMatch[1]) ?? $recMatch[1], " \t\n\r\0\x0B.,!?");
            if (strlen($candRec) >= 2) {
                $recipient = $candRec;
            }
        }

        // Extract explicit description field first if labelled (e.g. "description Project Demo")
        if (preg_match('/\b(?:description|desc|topic|agenda|subject|title|notes?)\s*(?:is|=|:|-)?\s*(.+)$/i', $working, $dm) === 1) {
            $rawDesc = trim($dm[1], " \t\n\r\0\x0B\"'");
            $working = trim(substr($working, 0, strlen($working) - strlen($dm[0])));
            // Strip any date/time accidentally trailed at the start or end of labelled description
            $cleanedDesc = $this->stripDateAndTimeTokens($rawDesc, allowBareTime: false);
            if ($cleanedDesc !== '') {
                $description = $cleanedDesc;
            }
            // Still scan $dm[1] in case date/time were embedded alongside description
            $date = $this->extractDateToken($rawDesc);
            $time = $this->extractTimeToken($rawDesc, allowBareHour: false);
        } elseif (preg_match('/\b(?:about|regarding)\s+(.+)$/i', $working, $am) === 1) {
            $rawDesc = trim($am[1], " \t\n\r\0\x0B\"'");
            $cleanedDesc = $this->stripDateAndTimeTokens($rawDesc, allowBareTime: false);
            if ($cleanedDesc !== '' && strlen($cleanedDesc) >= 2) {
                $description = $cleanedDesc;
            }
        }

        if ($date === '') {
            $date = $this->extractDateToken($working);
        }
        if ($time === '') {
            $time = $this->extractTimeToken($working, allowBareHour: $allowBareTime);
        }

        if ($description === '' && $allowImplicitDescription) {
            $remainder = $this->stripDateAndTimeTokens($working, allowBareTime: $allowBareTime);
            $remainder = preg_replace('/^(?:it\s+is|its|it\'s|for|about|on|at|meeting\s+is)\s+/i', '', $remainder) ?? $remainder;
            $remainder = trim($remainder, " \t\n\r\0\x0B.,;:-'\"");
            if ($remainder !== '' &&
                strlen($remainder) >= 2 &&
                preg_match('/^(?:ok|okay|yes|yeah|sure|am|pm|today|tomorrow|inniku|naalaiku)$/i', $remainder) !== 1) {
                $description = $remainder;
            }
        }

        return [
            'date' => $date,
            'time' => $time,
            'description' => $description,
            'recipient' => $recipient,
        ];
    }

    private function extractDateToken(string $text): string
    {
        if (preg_match('/\b(day\s+after\s+tomorrow)\b/i', $text) === 1) {
            return 'day after tomorrow';
        }
        if (preg_match('/\b(tomorrow|naalaiku)\b/i', $text) === 1) {
            return 'tomorrow';
        }
        if (preg_match('/\b(today|inniku)\b/i', $text) === 1) {
            return 'today';
        }
        if (preg_match('/\b(monday|tuesday|wednesday|thursday|friday|saturday|sunday)\b/i', $text, $wm) === 1) {
            return strtolower($wm[1]);
        }
        if (preg_match('/\b(\d{4}-\d{2}-\d{2}|\d{1,2}[\/-]\d{1,2}(?:[\/-]\d{2,4})?)\b/', $text, $dm) === 1) {
            return $dm[1];
        }
        return '';
    }

    private function extractTimeToken(string $text, bool $allowBareHour = false): string
    {
        if (preg_match('/\b(\d{1,2})(?:[:.](\d{2}))?\s*(a\.?\s*m\.?|p\.?\s*m\.?)\b/i', $text, $m) === 1) {
            $hour = max(1, min(12, (int) $m[1]));
            $min = isset($m[2]) && $m[2] !== '' ? str_pad((string) min(59, (int) $m[2]), 2, '0', STR_PAD_LEFT) : '00';
            $meridiem = str_contains(strtolower($m[3]), 'p') ? 'PM' : 'AM';
            return "{$hour}:{$min} {$meridiem}";
        }
        if (preg_match('/\b(morning|afternoon|evening|night)\s+(\d{1,2})(?:[:.](\d{2}))?\b/i', $text, $m) === 1) {
            $period = strtolower($m[1]);
            $hour = max(1, min(12, (int) $m[2]));
            $min = isset($m[3]) && $m[3] !== '' ? str_pad((string) min(59, (int) $m[3]), 2, '0', STR_PAD_LEFT) : '00';
            $meridiem = ($period === 'morning' && $hour !== 12) ? 'AM' : 'PM';
            return "{$hour}:{$min} {$meridiem}";
        }
        if (preg_match('/\b([01]?\d|2[0-3]):([0-5]\d)\b/', $text, $m) === 1) {
            $h24 = (int) $m[1];
            $min = $m[2];
            $meridiem = $h24 >= 12 ? 'PM' : 'AM';
            $h12 = $h24 % 12;
            if ($h12 === 0) {
                $h12 = 12;
            }
            return "{$h12}:{$min} {$meridiem}";
        }
        if (preg_match('/\b(?:at\s+)(\d{1,2})(?:\s*o\'?clock)?\b/i', $text, $m) === 1 ||
            preg_match('/\b(\d{1,2})\s*o\'?clock\b/i', $text, $m) === 1 ||
            ($allowBareHour && preg_match('/^\s*(\d{1,2})\s*$/', $text, $m) === 1)) {
            $h = (int) $m[1];
            if ($h >= 0 && $h <= 23) {
                $meridiem = ($h >= 8 && $h <= 11) ? 'AM' : 'PM';
                $h12 = $h % 12;
                if ($h12 === 0) {
                    $h12 = 12;
                }
                return "{$h12}:00 {$meridiem}";
            }
        }
        return '';
    }

    private function stripDateAndTimeTokens(string $text, bool $allowBareTime = false): string
    {
        $patterns = [
            '/\bday\s+after\s+tomorrow\b/i',
            '/\b(?:today|inniku|tomorrow|naalaiku)\b/i',
            '/\b(?:monday|tuesday|wednesday|thursday|friday|saturday|sunday)\b/i',
            '/\b(?:\d{4}-\d{2}-\d{2}|\d{1,2}[\/-]\d{1,2}(?:[\/-]\d{2,4})?)\b/',
            '/\b\d{1,2}(?:[:.]\d{2})?\s*(?:a\.?\s*m\.?|p\.?\s*m\.?)\b/i',
            '/\b(?:morning|afternoon|evening|night)\s+\d{1,2}(?:[:.]\d{2})?\b/i',
            '/\b(?:[01]?\d|2[0-3]):[0-5]\d\b/',
            '/\bat\s+\d{1,2}(?:\s*o\'?clock)?\b/i',
            '/\b\d{1,2}\s*o\'?clock\b/i',
        ];
        if ($allowBareTime) {
            $patterns[] = '/^\s*\d{1,2}\s*$/';
        }
        $stripped = preg_replace($patterns, ' ', $text) ?? $text;
        $stripped = preg_replace('/\b(?:on|at|for|and)\b(?=\s*(?:[,.;-]|$))/i', ' ', $stripped) ?? $stripped;
        $stripped = preg_replace('/\s+/', ' ', $stripped) ?? $stripped;
        return trim($stripped, " \t\n\r\0\x0B.,;:-'\"");
    }

    /**
     * @return array<string, mixed>
     */
    private function buildScheduledGmeetAction(
        string $date,
        string $time,
        string $description,
        string $recipient = ''
    ): array {
        $resolvedDate = $date !== '' ? $date : 'today';
        $subtitleParts = array_filter([$description, $resolvedDate, $time]);
        $fields = array_filter([
            'title' => "Google Meet: {$description}",
            'date' => $resolvedDate,
            'time' => $time,
            'description' => $description,
            'notes' => "{$description}\nGoogle Meet: https://meet.google.com/new",
        ], static fn (string $v): bool => $v !== '');

        return [
            'name' => 'gmeet_schedule',
            'title' => 'Schedule Google Meet',
            'subtitle' => implode(' • ', $subtitleParts),
            'payload' => [
                'type' => 'gmeet_schedule',
                'target_app' => 'calendar',
                'package_name' => $this->resolveAndroidPackage('calendar'),
                'url' => 'https://meet.google.com/new',
                'recipient' => $recipient,
                'fields' => $fields,
            ],
            'requires_approval' => true,
            'approval_status' => 'pending',
            'execution_status' => 'queued',
        ];
    }

    private function stripEmojis(string $text): string
    {
        $clean = preg_replace('/[\x{1F000}-\x{1FAFF}\x{2600}-\x{27BF}\x{2300}-\x{23FF}\x{2B00}-\x{2BFF}\x{FE00}-\x{FE0F}\x{200D}\x{20E3}]+/u', ' ', $text) ?? $text;
        return trim(preg_replace('/\s+/u', ' ', $clean) ?? $clean);
    }

    /**
     * Parses English and Tanglish WhatsApp chat / auto-send intents.
     *
     * @return array<string, mixed>|null
     */
    private function parseWhatsAppIntent(string $message): ?array
    {
        $message = $this->stripEmojis($message);
        $lower = strtolower($message);
        $hasWhatsApp = str_contains($lower, 'whatsapp')
            || preg_match('/(?:வாட்ஸ்அப்|व्हाट्सएप|व्हाट्सऐप|వాట్సాప్|വാട്സ്ആപ്പ്)/u', $message) === 1;
        $directWithBody = !$hasWhatsApp &&
            preg_match('/^(?:please\s+|i\s+want\s+to\s+|let\s+me\s+|can\s+you\s+)?(?:chat|message|msg)(?:\s+(?:with|to))?\s+(?!screen\b|page\b|window\b|tab\b|bot\b|ai\b|neo\b|mode\b|with\b|to\b)([a-z0-9+.\s_-]{2,40}?)\s+(?:saying|say|send|text|msg|that|:|-)\s+(.+)$/i', $message, $directMatch) === 1;
        $isDirectChatName = !$hasWhatsApp && !$directWithBody &&
            preg_match('/^(?:please\s+|i\s+want\s+to\s+|let\s+me\s+|can\s+you\s+)?(?:chat|message|msg)(?:\s+(?:with|to))?\s+(?!screen\b|page\b|window\b|tab\b|bot\b|ai\b|neo\b|mode\b)([a-z0-9+.\s_-]{2,40})$/i', $message, $directMatch) === 1;

        if (!$hasWhatsApp && !$directWithBody && !$isDirectChatName) {
            return null;
        }

        $recipient = '';
        $bodyText = '';

        if ($directWithBody || $isDirectChatName) {
            $recipient = trim($directMatch[1]);
            $bodyText = trim($directMatch[2] ?? '');
        } elseif (preg_match('/^whatsapp\s+la\s+(.+?)\s+ku\s+(.+?)(?:\s+(?:nu\s+)?(?:sollu|anupu|send\s+pannu|msg\s+pannu))?$/i', $message, $m) === 1) {
            $recipient = trim($m[1]);
            $bodyText = trim($m[2]);
        } elseif (preg_match('/\bsend\s+(.+?)\s+to\s+([a-z0-9+.\s_-]+?)\s+(?:on|in)\s+whatsapp\b/i', $message, $m) === 1) {
            $bodyText = trim($m[1]);
            $recipient = trim($m[2]);
        } elseif (preg_match('/\b(?:automatically\s+)?(?:send|sent|message|msg|text)\s+(?:to\s+)?([^\s.,!?]+)\s+(.+)$/i', preg_replace('/^.*?\bwhatsapp\b\s*/i', '', $message) ?? '', $m) === 1) {
            $recipient = trim($m[1]);
            $bodyText = trim($m[2]);
        } elseif (preg_match('/\b(?:go\s+to|chat\s+(?:with|to)|send\s+to|message|msg)\s+([a-z0-9+.\s_-]+?)\s*(?:\.\s*chat\s+(?:with|to)\s+\1\s*)?\b(?:chat\s+to|saying|say|send|text|msg|that|:|-)\s+(.+)$/i', $message, $m) === 1) {
            $recipient = trim($m[1]);
            $bodyText = trim($m[2]);
        } elseif (preg_match('/\b(?:open\s+(?:my\s+)?whatsapp\s+(?:and\s+)?(?:go\s+to|open|message|chat\s+(?:with|to))\s+|whatsapp\s+(?:chat|message|msg)\s+(?:with\s+|to\s+)?|chat\s+(?:with|to)\s+)([a-z0-9+.\s_-]+?)(?:\s+(?:on|in)\s+whatsapp)?(?:\s+(?:chat|saying|say|send|text|that|:|-)\s*(.*))?$/i', $message, $m) === 1) {
            $recipient = trim($m[1]);
            $bodyText = trim($m[2] ?? '');
        } elseif (preg_match('/^(?:please\s+)?whatsapp\s+([^\s.,!?]+)(?:\s+(?:saying|say|send|text|that|:|-))?\s*(.*)$/i', $message, $m) === 1) {
            $firstWord = strtolower(trim($m[1]));
            if (!in_array($firstWord, ['app', 'open', 'chat', 'web', 'automatically'], true)) {
                $recipient = trim($m[1]);
                $bodyText = trim($m[2] ?? '');
            }
        }

        $recipient = trim(preg_replace('/\b(?:on\s+whatsapp|in\s+whatsapp|chat)\b/i', '', $recipient) ?? $recipient, " \t\n\r\0\x0B.,!?");
        $bodyText = trim($bodyText, " \t\n\r\0\x0B\"'");

        if ($recipient === '' || !$this->isValidTarget($recipient)) {
            return null;
        }

        $digits = preg_replace('/[^\d+]/', '', $recipient) ?? '';
        $url = $digits !== ''
            ? 'https://wa.me/' . ltrim($digits, '+') . ($bodyText !== '' ? '?text=' . rawurlencode($bodyText) : '')
            : 'https://web.whatsapp.com';

        return [
            'name' => 'send_sms',
            'title' => $bodyText !== '' ? 'WhatsApp Auto-Send' : 'WhatsApp Chat',
            'subtitle' => $bodyText !== '' ? "To {$recipient}: {$bodyText}" : "Chat with {$recipient}",
            'payload' => [
                'recipient' => $recipient,
                'message' => $bodyText,
                'channel' => 'whatsapp',
                'auto_send' => $bodyText !== '',
                'url' => $url,
            ],
            'requires_approval' => true,
            'approval_status' => 'pending',
            'execution_status' => 'queued',
        ];
    }

    /**
     * Parses alarm requests in English and Tanglish and extracts hour, minute, time, and label.
     *
     * @return array<string, mixed>|null
     */
    private function parseAlarmIntent(string $message): ?array
    {
        $isAlarm = preg_match('/(?:\b(?:alarm|alaram|wake\s+me\s+up|eluppu)\b|அலாரம்|எழுப்பு|अलार्म|जगाओ|उठाओ|అలారం|లేపు|അലാറം|ഉണർത്തുക)/iu', $message) === 1;
        if (!$isAlarm) {
            return null;
        }

        if (preg_match('/(?<!\d)(\d{1,2})(?::(\d{2}))?\s*(a\.?\s*m\.?|p\.?\s*m\.?)?(?=$|[\s.,!?])/iu', $message, $tm) !== 1) {
            return null;
        }

        $hour = (int) $tm[1];
        $minute = isset($tm[2]) && $tm[2] !== '' ? (int) $tm[2] : 0;
        $meridiemRaw = isset($tm[3]) ? strtolower($tm[3]) : '';
        $meridiem = str_replace(['.', ' '], '', $meridiemRaw);

        if ($meridiem === 'pm' && $hour < 12) {
            $hour += 12;
        } elseif ($meridiem === 'am' && $hour === 12) {
            $hour = 0;
        } elseif ($meridiem === '' && preg_match('/\b(?:evening|night)\b|\bp\.?\s*m\.?(?=$|[\s.,!?])/i', $message) === 1 && $hour < 12) {
            $hour += 12;
        }

        if ($hour < 0 || $hour > 23 || $minute < 0 || $minute > 59) {
            return null;
        }

        $displayHour = $hour % 12 === 0 ? 12 : $hour % 12;
        $ampm = $hour >= 12 ? 'PM' : 'AM';
        $formattedTime = sprintf('%02d:%02d %s', $displayHour, $minute, $ampm);

        $label = preg_replace('/(?<!\d)\d{1,2}(?::\d{2})?\s*(?:a\.?\s*m\.?|p\.?\s*m\.?)?(?=$|[\s.,!?])/iu', ' ', $message) ?? $message;
        $label = preg_replace('/(?:\b(?:i\s+want\s+to|please|automate|to|set|an?|the|for|at|by|on|alarm|alaram|wake\s+me\s+up|ku|vai|set\s+pannu|today|tomorrow|morning|evening|night)\b|அலாரம்|எழுப்பு|अलार्म|जगाओ|उठाओ|అలారం|లేపు|അലാറം|ഉണർത്തുക)/iu', ' ', $label) ?? $label;
        $label = preg_replace('/(?:^|\s)(?:a\.?\s*m\.?|p\.?\s*m\.?)(?=$|[\s.,!?])/i', ' ', $label) ?? $label;
        $label = trim(preg_replace('/\s+/', ' ', $label) ?? '', " \t\n\r\0\x0B.,:-");
        if ($label === '') {
            $label = 'NEO AI Alarm';
        }

        return [
            'name' => 'set_alarm',
            'title' => 'Set Alarm',
            'subtitle' => "{$formattedTime} • {$label}",
            'payload' => [
                'time' => $formattedTime,
                'hour' => $hour,
                'minute' => $minute,
                'label' => $label,
            ],
            'requires_approval' => true,
            'approval_status' => 'pending',
            'execution_status' => 'queued',
        ];
    }

    private function isSmallTalkGreeting(string $message): bool
    {
        $clean = strtolower(trim($message, " \t\n\r\0\x0B.,!?"));
        return preg_match('/^(?:hi+|hello+|hey+|vanakkam|namaste|good\s+(?:morning|afternoon|evening)|how\s+are\s+you|வணக்கம்|नमस्ते|నమస్కారం|നമസ്കാരം)$/iu', $clean) === 1;
    }

    private function isPersonalInfoQuery(string $message): bool
    {
        return preg_match(
            '/\b(?:who\s+am\s+i|what(?:\s+is|\'s)?\s+my\s+(?:name|email|phone|number|city|location|job|occupation|birthday|dob|bio|nickname)|where\s+do\s+i\s+live|what\s+do\s+you\s+(?:know|remember)\s+(?:about\s+me)?|saved\s+(?:notes|memories)|account\s+stats|(?:database|db)\s+stats|how\s+many\s+(?:conversations|messages|actions)|my\s+(?:personal\s+info(?:rmation)?|profile|details|memories|notes|name|email|stats))\b/i',
            $message
        ) === 1;
    }

    private function isStatsQuery(string $message): bool
    {
        return preg_match(
            '/\b(?:account\s+stats|(?:database|db)\s+stats|my\s+stats|how\s+many\s+(?:conversations|messages|actions)|conversation\s+count|message\s+count)\b/i',
            $message
        ) === 1;
    }

    private function buildPersonalInfoReply(
        ProfileService $profileService,
        int $userId,
        string $message,
        bool $includeStats = false
    ): string
    {
        try {
            $data = $profileService->getPersonalInfo($userId);
        } catch (Throwable) {
            return 'Unable to fetch your personal profile from the database right now.';
        }
        $p = $data['profile'];
        $lower = strtolower($message);

        if ($includeStats) {
            $stats = $data['stats'];
            return sprintf(
                'Your account currently has %d conversations, %d messages, and %d saved actions.',
                $stats['conversationsCount'],
                $stats['messagesCount'],
                $stats['savedActionsCount']
            );
        }
        if (str_contains($lower, 'email')) {
            return 'Your registered email is ' . ($p['email'] ?? 'not set') . '.';
        }
        if (str_contains($lower, 'phone') || str_contains($lower, 'number')) {
            return !empty($p['phone'])
                ? 'Your saved phone number is ' . $p['phone'] . '.'
                : 'You have not saved a phone number in Personal Info yet.';
        }
        if (str_contains($lower, 'city') || str_contains($lower, 'live') || str_contains($lower, 'location')) {
            return !empty($p['city'])
                ? 'Your saved city is ' . $p['city'] . '.'
                : 'You have not saved your city in Personal Info yet.';
        }
        if (str_contains($lower, 'remember') || str_contains($lower, 'notes') || str_contains($lower, 'memor')) {
            if (empty($data['memories'])) {
                return 'You have not saved any personal notes or memories yet.';
            }
            $texts = array_map(
                static fn (array $m): string => (string) ($m['memory_text'] ?? ''),
                array_slice($data['memories'], 0, 8)
            );
            $texts = array_values(array_filter($texts, static fn (string $t): bool => $t !== ''));
            return 'Here is what I remember from your saved notes: ' . implode('; ', $texts) . '.';
        }
        if (str_contains($lower, 'name') || str_contains($lower, 'who am i')) {
            $name = !empty($p['fullName']) ? $p['fullName'] : 'Guest';
            $extra = !empty($p['nickname']) ? " (nickname: {$p['nickname']})" : '';
            $city = !empty($p['city']) ? " from {$p['city']}" : '';
            return "You are {$name}{$extra}{$city}.";
        }

        $fields = [];
        if (!empty($p['fullName'])) $fields[] = "Name: {$p['fullName']}";
        if (!empty($p['email'])) $fields[] = "Email: {$p['email']}";
        if (!empty($p['phone'])) $fields[] = "Phone: {$p['phone']}";
        if (!empty($p['city'])) $fields[] = "City: {$p['city']}";
        if (!empty($p['occupation'])) $fields[] = "Occupation: {$p['occupation']}";
        if (!empty($data['memories'])) {
            $fields[] = count($data['memories']) . ' saved personal memories';
        }
        return 'Here is your saved MySQL profile: ' . implode(', ', $fields) . '.';
    }

    private function resolveAndroidPackage(string $targetApp): string
    {
        return match (strtolower(trim($targetApp))) {
            'calendar', 'google calendar' => 'com.google.android.calendar',
            'notes', 'keep', 'google keep', 'note' => 'com.google.android.keep',
            'gmail', 'mail' => 'com.google.android.gm',
            'whatsapp' => 'com.whatsapp',
            'youtube' => 'com.google.android.youtube',
            'youtube music', 'yt music' => 'com.google.android.apps.youtube.music',
            'maps', 'google maps' => 'com.google.android.apps.maps',
            'chrome', 'google chrome', 'browser' => 'com.android.chrome',
            'contacts', 'contact' => 'com.google.android.contacts',
            'phone', 'dialer' => 'com.google.android.dialer',
            'messages', 'sms', 'messaging' => 'com.google.android.apps.messaging',
            'settings' => 'com.android.settings',
            'calculator', 'calc' => 'com.coloros.calculator',
            'clock', 'alarm', 'alarm clock' => 'com.coloros.alarmclock',
            'gallery', 'album' => 'com.coloros.gallery3d',
            'photos', 'google photos' => 'com.google.android.apps.photos',
            'files', 'file manager' => 'com.coloros.filemanager',
            'play store', 'playstore' => 'com.android.vending',
            'gpay', 'google pay', 'pay' => 'com.google.android.apps.nbu.paisa.user',
            'drive', 'google drive' => 'com.google.android.apps.docs',
            'docs', 'google docs' => 'com.google.android.apps.docs.editors.docs',
            'sheets', 'google sheets' => 'com.google.android.apps.docs.editors.sheets',
            'meet', 'google meet' => 'com.google.android.apps.tachyon',
            'flipkart' => 'com.flipkart.android',
            'canva' => 'com.canva.editor',
            'wps', 'wps office' => 'cn.wps.moffice_eng',
            'adobe', 'pdf', 'adobe reader' => 'com.adobe.reader',
            'weather' => 'com.coloros.weather2',
            'fm', 'fm radio', 'radio' => 'com.android.fmradio',
            'recorder', 'sound recorder', 'voice recorder' => 'com.coloros.soundrecorder',
            'compass' => 'com.coloros.compass2',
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
        $clean = preg_replace(
            [
                '/\bchorme\b/i',
                '/\bcrome\b/i',
                '/\byoutub\b/i',
                '/\bu\s+tube\b/i',
                '/\bgogle\b/i',
                '/\b(?:watsapp|whatsup|what\s+app|what\'?s\s+app|whats\s+up)\b/i',
                '/\b(?:google\s+meat|google\s+mith|google\s+mid|g\s+meet)\b/i',
                '/\b(?:alaram|alram)\b/i',
                '/\bcalender\b/i',
                '/\b(?:remineder|remaindar)\b/i',
                '/\binstgram\b/i',
                '/\bgamil\b/i',
                '/\bspotfy\b/i',
            ],
            [
                'chrome',
                'chrome',
                'youtube',
                'youtube',
                'google',
                'whatsapp',
                'google meet',
                'alarm',
                'calendar',
                'reminder',
                'instagram',
                'gmail',
                'spotify',
            ],
            $clean
        ) ?? $clean;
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
            'health_schedule', 'create_schedule', 'update_schedule', 'disable_schedule', 'enable_schedule', 'delete_schedule' => $this->buildHealthScheduleActionFromAiJson($jsonString),
            default => null,
        };
    }

    /**
     * Parses Smart Health Schedule voice/chat commands (bedtime, sleep lock,
     * advance notification offset, wake-up, or repeating hydration/health reminders).
     *
     * @return array<string, mixed>|null
     */
    private function parseHealthScheduleIntent(string $message): ?array
    {
        $clean = trim($this->stripEmojis($message));
        $lower = strtolower($clean);

        // 1. Recurring interval custom health reminders (e.g., "Remind me to drink water every two hours")
        if (preg_match(
            '/\b(?:remind\s+me(?:\s+to)?|set\s+(?:a\s+)?reminder(?:\s+to)?)\s+(.+?)\s+every\s+(1|2|3|4|5|6|one|two|three|four|five|six|\d+)\s+hours?\b/i',
            $clean,
            $intervalMatch
        ) === 1) {
            $task = trim($intervalMatch[1], " \t\n\r\0\x0B.,!?");
            $wordToNum = ['one' => 1, 'two' => 2, 'three' => 3, 'four' => 4, 'five' => 5, 'six' => 6];
            $rawHours = strtolower($intervalMatch[2]);
            $hours = $wordToNum[$rawHours] ?? (int) $rawHours;
            $hours = max(1, min(12, $hours));

            return $this->makeHealthScheduleAction(
                title: 'Smart Health Reminder',
                subtitle: "{$task} (every {$hours} hours)",
                payload: [
                    'intent' => 'create_schedule',
                    'schedule_type' => 'custom',
                    'name' => ucfirst($task),
                    'time' => '09:00',
                    'notification_offset_minutes' => 0,
                    'repeat' => 'interval',
                    'interval_hours' => $hours,
                    'action' => 'none',
                ]
            );
        }

        $mentionsSleepOrLock = preg_match('/\b(bedtime|bed\s*time|sleeping|sleep|thoonga|lock\s+(?:my\s+)?(?:phone|screen)|wake[\s-]*up\s+schedule)\b/i', $lower) === 1;
        if (!$mentionsSleepOrLock) {
            return null;
        }

        // 2. Disable / enable / delete bedtime or health schedule
        if (preg_match('/\b(disable|turn\s+off|pause|stop|cancel|delete|remove|mute)\b/i', $lower) === 1) {
            $isDelete = preg_match('/\b(delete|remove)\b/i', $lower) === 1;
            $type = str_contains($lower, 'wake') ? 'wake_up' : 'bedtime';
            return $this->makeHealthScheduleAction(
                title: $isDelete ? 'Remove Health Schedule' : 'Disable Health Schedule',
                subtitle: $isDelete ? "Delete {$type} schedule" : "Disable {$type} reminders",
                payload: [
                    'intent' => $isDelete ? 'delete_schedule' : 'disable_schedule',
                    'schedule_type' => $type,
                    'enabled' => false,
                ]
            );
        }

        if (preg_match('/\b(enable|turn\s+on|resume)\b/i', $lower) === 1 &&
            preg_match('/\b\d{1,2}(?::\d{2})?\s*(?:am|pm)\b/i', $lower) !== 1 &&
            !str_contains($lower, 'lock')
        ) {
            $type = str_contains($lower, 'wake') ? 'wake_up' : 'bedtime';
            return $this->makeHealthScheduleAction(
                title: 'Enable Health Schedule',
                subtitle: "Enable {$type} reminders",
                payload: [
                    'intent' => 'enable_schedule',
                    'schedule_type' => $type,
                    'enabled' => true,
                ]
            );
        }

        // 3. Extract optional time ("to 11 PM", "at 10:30 PM", "23:00")
        $parsedTime = $this->extract24HourTime($lower);

        // 4. Extract advance notification offset ("10 minutes before", "notify me 15 min before")
        $offset = null;
        if (preg_match('/(\d{1,3})\s*(?:min(?:ute)?s?)\s*(?:before|prior|advance|earlier)/i', $lower, $offMatch) === 1) {
            $offset = max(0, min(120, (int) $offMatch[1]));
        }

        $wantsLock = preg_match('/\block\s+(?:my\s+)?(?:phone|screen|device)\b/i', $lower) === 1;
        $isUpdate = preg_match('/\b(change|update|move|shift|modify|notify\s+me)\b/i', $lower) === 1 && !$wantsLock;
        $type = str_contains($lower, 'wake') ? 'wake_up' : 'bedtime';
        $repeat = match (true) {
            str_contains($lower, 'weekday') => 'weekdays',
            str_contains($lower, 'weekend') => 'weekends',
            str_contains($lower, 'tonight') || str_contains($lower, 'today') || str_contains($lower, 'once') => 'once',
            default => 'daily',
        };

        $payload = [
            'intent' => $isUpdate ? 'update_schedule' : 'create_schedule',
            'schedule_type' => $type,
            'name' => $type === 'wake_up' ? 'Wake-Up Reminder' : 'Bedtime',
            'repeat' => $repeat,
            'action' => $wantsLock ? 'lock_screen' : 'none',
        ];
        if ($parsedTime !== null) {
            $payload['time'] = $parsedTime;
        }
        if ($offset !== null) {
            $payload['notification_offset_minutes'] = $offset;
        } elseif (!$isUpdate) {
            $payload['notification_offset_minutes'] = 10;
        }

        $parts = [];
        $parts[] = $payload['name'];
        if (isset($payload['time'])) {
            $parts[] = 'at ' . $payload['time'];
        }
        if (isset($payload['notification_offset_minutes'])) {
            $parts[] = $payload['notification_offset_minutes'] . 'm early reminder';
        }
        if ($wantsLock) {
            $parts[] = 'Lock screen (requires confirmation)';
        }

        return $this->makeHealthScheduleAction(
            title: $wantsLock ? 'Smart Bedtime + Screen Lock' : 'Smart Health Schedule',
            subtitle: implode(' • ', $parts),
            payload: $payload
        );
    }

    /**
     * @param array<string, mixed> $payload
     * @return array<string, mixed>
     */
    private function makeHealthScheduleAction(string $title, string $subtitle, array $payload): array
    {
        return [
            'name' => 'health_schedule',
            'title' => $title,
            'subtitle' => $subtitle,
            'payload' => $payload,
            'requires_approval' => true,
            'approval_status' => 'pending',
            'execution_status' => 'queued',
        ];
    }

    /**
     * Parses untrusted Qwen2.5 structured JSON schedule payloads safely.
     *
     * @return array<string, mixed>|null
     */
    private function buildHealthScheduleActionFromAiJson(string $jsonString): ?array
    {
        try {
            $data = json_decode($jsonString, true, 16, JSON_THROW_ON_ERROR);
        } catch (JsonException) {
            return null;
        }
        if (!is_array($data)) {
            return null;
        }

        $intent = strtolower(trim((string) ($data['intent'] ?? 'create_schedule')));
        $allowedIntents = ['create_schedule', 'update_schedule', 'toggle_schedule', 'disable_schedule', 'enable_schedule', 'delete_schedule'];
        if (!in_array($intent, $allowedIntents, true)) {
            return null;
        }

        $type = strtolower(trim((string) ($data['schedule_type'] ?? 'bedtime')));
        if (!in_array($type, ['bedtime', 'wake_up', 'custom'], true)) {
            $type = 'custom';
        }

        $payload = [
            'intent' => $intent,
            'schedule_type' => $type,
            'name' => isset($data['name']) && is_string($data['name']) && trim($data['name']) !== ''
                ? trim($data['name'])
                : ($type === 'bedtime' ? 'Bedtime' : ($type === 'wake_up' ? 'Wake-Up Reminder' : 'Health Reminder')),
            'repeat' => isset($data['repeat']) && is_string($data['repeat']) ? strtolower(trim($data['repeat'])) : 'daily',
            'action' => isset($data['action']) && is_string($data['action']) && strtolower(trim($data['action'])) === 'lock_screen'
                ? 'lock_screen'
                : 'none',
        ];

        if (isset($data['time']) && is_string($data['time']) && preg_match('/^([01]?\d|2[0-3]):([0-5]\d)$/', trim($data['time'])) === 1) {
            $payload['time'] = sprintf('%02d:%02d', ...(array_map('intval', explode(':', trim($data['time'])))));
        }
        if (isset($data['notification_offset_minutes']) && is_numeric($data['notification_offset_minutes'])) {
            $payload['notification_offset_minutes'] = max(0, min(120, (int) $data['notification_offset_minutes']));
        }
        if (isset($data['interval_hours']) && is_numeric($data['interval_hours'])) {
            $payload['interval_hours'] = max(1, min(12, (int) $data['interval_hours']));
        }

        return $this->makeHealthScheduleAction(
            title: $payload['action'] === 'lock_screen' ? 'Smart Bedtime + Screen Lock' : 'Smart Health Schedule',
            subtitle: $payload['name'] . (isset($payload['time']) ? ' • ' . $payload['time'] : ''),
            payload: $payload
        );
    }

    private function extract24HourTime(string $lower): ?string
    {
        if (preg_match('/\b(\d{1,2})(?::(\d{2}))?\s*(a\.?\s*m\.?|p\.?\s*m\.?)\b/i', $lower, $m) === 1) {
            $h = (int) $m[1];
            $min = isset($m[2]) && $m[2] !== '' ? (int) $m[2] : 0;
            $meridiem = str_replace(['.', ' '], '', strtolower($m[3]));
            if ($h >= 1 && $h <= 12 && $min >= 0 && $min <= 59) {
                if ($meridiem === 'pm' && $h !== 12) {
                    $h += 12;
                } elseif ($meridiem === 'am' && $h === 12) {
                    $h = 0;
                }
                return sprintf('%02d:%02d', $h, $min);
            }
        }
        if (preg_match('/\b([01]?\d|2[0-3]):([0-5]\d)\b/', $lower, $m24) === 1) {
            return sprintf('%02d:%02d', (int) $m24[1], (int) $m24[2]);
        }
        if (preg_match('/\b(\d{1,2})\s*(?:manikku|mani)\b/i', $lower, $mt) === 1) {
            $h = (int) $mt[1];
            if ($h >= 1 && $h <= 12 && $h < 12) {
                $h += 12;
            }
            return sprintf('%02d:00', $h % 24);
        }
        return null;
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
