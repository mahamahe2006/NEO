import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants/neo_constants.dart';
import '../../core/theme/neo_spacing.dart';
import '../../shared/models/neo_models.dart';
import '../../shared/providers/neo_providers.dart';
import '../../shared/widgets/neo_creature.dart';
import '../../shared/widgets/neo_error_state.dart';
import '../../shared/widgets/neo_status_chip.dart';

/// Six-state AI Voice Assistant experience:
/// Idle, Listening, Processing, Responding, Speaking, Error.
class VoiceScreen extends ConsumerStatefulWidget {
  const VoiceScreen({super.key});

  @override
  ConsumerState<VoiceScreen> createState() => _VoiceScreenState();
}

class _VoiceScreenState extends ConsumerState<VoiceScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _waveController;

  @override
  void initState() {
    super.initState();
    _waveController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1100),
    );
  }

  @override
  void dispose() {
    _waveController.dispose();
    super.dispose();
  }

  CreatureMood _mapMood(VoiceSessionStatus status) {
    return switch (status) {
      VoiceSessionStatus.idle => CreatureMood.idle,
      VoiceSessionStatus.listening => CreatureMood.listening,
      VoiceSessionStatus.processing => CreatureMood.processing,
      VoiceSessionStatus.responding => CreatureMood.responding,
      VoiceSessionStatus.speaking => CreatureMood.speaking,
      VoiceSessionStatus.error => CreatureMood.error,
    };
  }

  (String, NeoStatusTone) _statusMeta(VoiceSessionStatus status) {
    return switch (status) {
      VoiceSessionStatus.idle => ('Idle — Ready', NeoStatusTone.neutral),
      VoiceSessionStatus.listening => ('Listening...', NeoStatusTone.info),
      VoiceSessionStatus.processing => ('Processing speech...', NeoStatusTone.info),
      VoiceSessionStatus.responding => ('Generating reply...', NeoStatusTone.info),
      VoiceSessionStatus.speaking => ('Speaking response...', NeoStatusTone.success),
      VoiceSessionStatus.error => ('Audio Error', NeoStatusTone.error),
    };
  }

  @override
  Widget build(BuildContext context) {
    final VoiceSessionState voice = ref.watch(voiceProvider);
    final NeoLanguage language = ref.watch(languageProvider);
    final bool animateWave = voice.status == VoiceSessionStatus.listening ||
        voice.status == VoiceSessionStatus.speaking;

    if (animateWave && !_waveController.isAnimating) {
      _waveController.repeat();
    } else if (!animateWave && _waveController.isAnimating) {
      _waveController.stop();
      _waveController.value = 0.0;
    }

    final (String stateLabel, NeoStatusTone stateTone) = _statusMeta(voice.status);
    final ColorScheme colorScheme = Theme.of(context).colorScheme;
    final TextTheme textTheme = Theme.of(context).textTheme;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Voice Assistant'),
        actions: <Widget>[
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: NeoStatusChip(label: stateLabel, tone: stateTone),
          ),
        ],
      ),
      body: SafeArea(
        child: LayoutBuilder(
          builder: (BuildContext context, BoxConstraints constraints) {
            return SingleChildScrollView(
              padding: NeoSpacing.pagePadding,
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  minHeight:
                      (constraints.maxHeight - 40).clamp(0.0, double.infinity),
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: <Widget>[
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      alignment: WrapAlignment.center,
                      children: NeoLanguage.values.map((NeoLanguage lang) {
                        return ChoiceChip(
                          label: Text(lang.label),
                          selected: lang == language,
                          onSelected: (_) => ref
                              .read(languageProvider.notifier)
                              .setLanguage(lang),
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 18),
                    Column(
                      children: <Widget>[
                        GestureDetector(
                          onTap: () {
                            if (voice.status == VoiceSessionStatus.idle ||
                                voice.status == VoiceSessionStatus.error) {
                              ref.read(voiceProvider.notifier).startListening();
                            } else {
                              ref.read(voiceProvider.notifier).stopSession();
                            }
                          },
                          child: NeoCreature(
                            size: 164,
                            mood: _mapMood(voice.status),
                          ),
                        ),
                        const SizedBox(height: 12),
                        SizedBox(
                          height: 44,
                          child: AnimatedBuilder(
                            animation: _waveController,
                            builder: (BuildContext context, Widget? child) {
                              return Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: List<Widget>.generate(17, (int index) {
                                  final double wave = animateWave
                                      ? (math.sin(
                                                (_waveController.value *
                                                        2 *
                                                        math.pi) +
                                                    (index * 0.5),
                                              ) +
                                              1) /
                                          2
                                      : 0.15;
                                  final double height = 8 + (wave * 32);
                                  return Container(
                                    width: 4.5,
                                    height: height,
                                    margin: const EdgeInsets.symmetric(
                                      horizontal: 2.5,
                                    ),
                                    decoration: BoxDecoration(
                                      color: animateWave && !voice.isMuted
                                          ? colorScheme.primary
                                          : colorScheme.outlineVariant,
                                      borderRadius: BorderRadius.circular(99),
                                    ),
                                  );
                                }),
                              );
                            },
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    if (voice.errorMessage != null)
                      NeoErrorState(
                        title: 'Voice Pipeline Notice',
                        message: voice.errorMessage!,
                        onRetry: () =>
                            ref.read(voiceProvider.notifier).startListening(),
                      )
                    else ...<Widget>[
                      if (voice.transcribedSpeech.isNotEmpty)
                        Card(
                          child: Padding(
                            padding: NeoSpacing.cardPadding,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: <Widget>[
                                Text(
                                  'Transcribed Speech',
                                  style: textTheme.labelMedium,
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  voice.transcribedSpeech,
                                  style: textTheme.bodyLarge,
                                ),
                              ],
                            ),
                          ),
                        ),
                      if (voice.assistantResponse.isNotEmpty) ...<Widget>[
                        const SizedBox(height: 10),
                        Card(
                          child: Padding(
                            padding: NeoSpacing.cardPadding,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: <Widget>[
                                Text(
                                  'NEO Response',
                                  style: textTheme.labelMedium?.copyWith(
                                    color: colorScheme.primary,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  voice.assistantResponse,
                                  style: textTheme.bodyLarge,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ],
                    const SizedBox(height: 18),
                    Column(
                      children: <Widget>[
                        Text(
                          'Preview Voice States',
                          style: textTheme.labelMedium,
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          alignment: WrapAlignment.center,
                          children: VoiceSessionStatus.values.map((s) {
                            return ChoiceChip(
                              label: Text(
                                s.name[0].toUpperCase() + s.name.substring(1),
                              ),
                              selected: voice.status == s,
                              onSelected: (_) => ref
                                  .read(voiceProvider.notifier)
                                  .setStatusPreview(s),
                            );
                          }).toList(),
                        ),
                        const SizedBox(height: 16),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: <Widget>[
                            OutlinedButton.icon(
                              onPressed: () =>
                                  ref.read(voiceProvider.notifier).toggleMute(),
                              icon: Icon(
                                voice.isMuted
                                    ? Icons.mic_off_rounded
                                    : Icons.mic_none_rounded,
                              ),
                              label: Text(voice.isMuted ? 'Unmute' : 'Mute'),
                            ),
                            const SizedBox(width: 12),
                            FilledButton.icon(
                              onPressed: voice.status == VoiceSessionStatus.idle
                                  ? () => ref
                                      .read(voiceProvider.notifier)
                                      .startListening()
                                  : () => ref
                                      .read(voiceProvider.notifier)
                                      .stopSession(),
                              icon: Icon(
                                voice.status == VoiceSessionStatus.idle
                                    ? Icons.mic_rounded
                                    : Icons.stop_rounded,
                              ),
                              label: Text(
                                voice.status == VoiceSessionStatus.idle
                                    ? 'Start Listening'
                                    : 'Stop',
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
