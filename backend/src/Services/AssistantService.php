<?php

declare(strict_types=1);

namespace NeoAi\Services;

/**
 * Generates structured assistant responses and interactive choice cards
 * demonstrating NEO AI's conversational workflow.
 */
final class AssistantService
{
    /**
     * Returns curated Explore topics for the Home screen.
     *
     * @return list<array<string, string>>
     */
    public function getTopics(): array
    {
        return [
            [
                'title' => 'Daily Productivity',
                'subtitle' => 'Prioritize tasks and structure your day',
                'category' => 'Productivity',
                'prompt' => 'Plan my day and prioritize top tasks',
            ],
            [
                'title' => 'Learn Anything Fast',
                'subtitle' => 'Step-by-step study plans with active recall',
                'category' => 'Research',
                'prompt' => 'How can I learn a new skill quickly?',
            ],
            [
                'title' => 'Code & Architecture',
                'subtitle' => 'Debug issues and structure clean solutions',
                'category' => 'Productivity',
                'prompt' => 'Help me design or debug a clean solution for ',
            ],
            [
                'title' => 'Smart Dinner & Plans',
                'subtitle' => 'Interactive recommendations based on your mood',
                'category' => 'Top picks',
                'prompt' => 'Find somewhere for dinner Friday',
            ],
        ];
    }

    /**
     * Produces either an interactive choice card to clarify intent or a
     * structured numbered response once the user's preference is known.
     *
     * @return array<string, mixed>
     */
    public function respond(string $message, ?string $choice, string $language): array
    {
        $lower = strtolower($message);

        if ($choice === null || trim($choice) === '') {
            if (str_contains($lower, 'dinner') || str_contains($lower, 'restaurant') || str_contains($lower, 'eat')) {
                return [
                    'reply' => 'Let us narrow down the atmosphere first so I can give you the best Friday spots:',
                    'choiceCard' => [
                        'question' => 'Somewhere quiet or somewhere loud?',
                        'options' => [
                            ['label' => 'Quiet', 'value' => 'quiet', 'icon' => 'nightlight'],
                            ['label' => 'Loud', 'value' => 'loud', 'icon' => 'music'],
                        ],
                    ],
                ];
            }

            if (str_contains($lower, 'learn') || str_contains($lower, 'study') || str_contains($lower, 'language')) {
                return [
                    'reply' => 'Choose the learning style you prefer so I can tailor your plan:',
                    'choiceCard' => [
                        'question' => 'Quick overview or deep step-by-step roadmap?',
                        'options' => [
                            ['label' => 'Quick Overview', 'value' => 'quick', 'icon' => 'bolt'],
                            ['label' => 'Step-by-Step', 'value' => 'deep', 'icon' => 'school'],
                        ],
                    ],
                ];
            }

            if (str_contains($lower, 'plan') || str_contains($lower, 'day') || str_contains($lower, 'task')) {
                return [
                    'reply' => 'Pick your focus mode for today:',
                    'choiceCard' => [
                        'question' => 'Deep work blocks or quick wins first?',
                        'options' => [
                            ['label' => 'Deep Focus', 'value' => 'deep_focus', 'icon' => 'tune'],
                            ['label' => 'Quick Wins', 'value' => 'quick_wins', 'icon' => 'bolt'],
                        ],
                    ],
                ];
            }
        }

        return [
            'reply' => $this->buildStructuredReply($message, $choice, $language),
            'choiceCard' => null,
        ];
    }

    private function buildStructuredReply(string $message, ?string $choice, string $language): string
    {
        $lower = strtolower($message);
        $normalizedChoice = $choice !== null ? strtolower(trim($choice)) : '';

        if ($normalizedChoice === 'quiet' || $normalizedChoice === 'loud') {
            $vibe = $normalizedChoice === 'quiet' ? 'calm, intimate' : 'lively, energetic';
            return "Here is a curated {$vibe} Friday dinner plan ({$language}):\n\n"
                . "1. Atmosphere Pick\n"
                . ($normalizedChoice === 'quiet'
                    ? "Look for candlelit courtyard dining or acoustic lounge seating away from main bar speakers.\n\n"
                    : "Look for rooftop tapas, live-music bistros, or bustling open-kitchen dining rooms.\n\n")
                . "2. Timing Tip\n"
                . "Book around 7:15 PM to avoid peak 8:30 PM wait times while catching the best Friday energy.\n\n"
                . "3. Next Step\n"
                . "Reply with your neighborhood and budget and I will refine 3 specific menu styles.";
        }

        if ($normalizedChoice === 'quick' || $normalizedChoice === 'deep' || str_contains($lower, 'learn')) {
            $modeLabel = $normalizedChoice === 'quick' ? 'Fast-Track' : 'Step-by-Step';
            return "Here is your {$modeLabel} learning blueprint ({$language}):\n\n"
                . "1. Set Clear Goals\n"
                . "Define one measurable target for the next 14 days instead of trying to learn everything at once.\n\n"
                . "2. Use Active Recall\n"
                . "Spend 20% of your time reading/watching and 80% practicing, summarizing aloud, or building small examples.\n\n"
                . "3. Daily Micro-Loop\n"
                . "Review yesterday's key notes for 5 minutes before starting today's 25-minute focused block.";
        }

        if ($normalizedChoice === 'deep_focus' || $normalizedChoice === 'quick_wins' || str_contains($lower, 'plan')) {
            $strategy = $normalizedChoice === 'quick_wins'
                ? 'Clear 2-3 small blockers in 20 minutes to build momentum'
                : 'Protect a 90-minute uninterrupted block for your hardest task first';
            return "Here is a structured action plan ({$language}):\n\n"
                . "1. Top Priority Anchor\n"
                . "{$strategy}.\n\n"
                . "2. Time-Boxed Afternoon\n"
                . "Group messages, reviews, and errands into one 45-minute batch so they do not fragment your focus.\n\n"
                . "3. Evening Shutdown\n"
                . "Write tomorrow's #1 priority before closing your workspace.";
        }

        return "Here is a structured breakdown for your request ({$language}):\n\n"
            . "1. Core Goal\n"
            . "You asked: \"{$message}\"\n\n"
            . "2. Recommended Approach\n"
            . "Break the task into a clear input, the smallest working step, and one quick verification check.\n\n"
            . "3. Ready to Continue\n"
            . "Share extra context (audience, constraints, or examples) and I will tailor the next step.";
    }
}
