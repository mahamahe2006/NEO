import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/constants/neo_constants.dart';
import '../../../core/routes/app_routes.dart';
import '../../../services/api/permission_service.dart';
import '../../../shared/widgets/neo_brand_pill.dart';
import '../../../shared/widgets/neo_pill_button.dart';
import '../../../shared/widgets/neo_scaffold_frame.dart';
import '../widgets/voice_orb_stage.dart';
import '../widgets/voice_waveform.dart';

/// Screen 2: Splash Screen – Voice Orb.
/// Signature animated NEO AI voice interface with 5 states (Idle, Listening,
/// Processing, Speaking, Completed), audio waveform, 3-button dock, and Sign Up / Sign In.
class VoiceOrbScreen extends ConsumerStatefulWidget {
  const VoiceOrbScreen({super.key});

  @override
  ConsumerState<VoiceOrbScreen> createState() => _VoiceOrbScreenState();
}

class _VoiceOrbScreenState extends ConsumerState<VoiceOrbScreen> {
  VoiceOrbState _voiceState = VoiceOrbState.idle;
  Timer? _completedResetTimer;

  @override
  void dispose() {
    _completedResetTimer?.cancel();
    super.dispose();
  }

  void _setVoiceState(VoiceOrbState next) {
    _completedResetTimer?.cancel();
    setState(() => _voiceState = next);

    // Completed state shows smooth success animation, then returns cleanly to Idle.
    if (next == VoiceOrbState.completed) {
      _completedResetTimer = Timer(const Duration(milliseconds: 1600), () {
        if (mounted && _voiceState == VoiceOrbState.completed) {
          setState(() => _voiceState = VoiceOrbState.idle);
        }
      });
    }
  }

  Future<void> _handleMicTap() async {
    if (_voiceState == VoiceOrbState.idle) {
      final MicPermissionResult perm =
          await ref.read(permissionServiceProvider).requestMicrophone();
      if (!mounted) {
        return;
      }
      if (perm == MicPermissionResult.denied ||
          perm == MicPermissionResult.permanentlyDenied) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Microphone permission denied. Previewing Listening state in UI.',
            ),
          ),
        );
      }
      _setVoiceState(VoiceOrbState.listening);
      return;
    }

    final int nextIndex =
        (_voiceState.index + 1) % VoiceOrbState.values.length;
    _setVoiceState(VoiceOrbState.values[nextIndex]);
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme colorScheme = Theme.of(context).colorScheme;
    final TextTheme textTheme = Theme.of(context).textTheme;

    return NeoScaffoldFrame(
      padding: const EdgeInsets.symmetric(
        horizontal: NeoConstants.pageMargin,
        vertical: NeoConstants.gutterMd,
      ),
      child: LayoutBuilder(
        builder: (BuildContext context, BoxConstraints constraints) {
          return SingleChildScrollView(
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: constraints.maxHeight),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: <Widget>[
                  Column(
                    children: <Widget>[
                      VoiceOrbStage(
                        state: _voiceState,
                        onTapOrb: _handleMicTap,
                      ),
                      const SizedBox(height: NeoConstants.gutterSm),
                      VoiceWaveform(state: _voiceState),
                      const SizedBox(height: NeoConstants.gutterMd),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        alignment: WrapAlignment.center,
                        children: VoiceOrbState.values.map((VoiceOrbState s) {
                          final bool selected = s == _voiceState;
                          return Material(
                            color: selected
                                ? colorScheme.surfaceContainerHigh
                                : colorScheme.surface,
                            shape: StadiumBorder(
                              side: BorderSide(
                                color: selected
                                    ? colorScheme.primary.withValues(alpha: 0.65)
                                    : colorScheme.outlineVariant
                                        .withValues(alpha: 0.5),
                              ),
                            ),
                            child: InkWell(
                              onTap: () => _setVoiceState(s),
                              customBorder: const StadiumBorder(),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 11,
                                  vertical: 6,
                                ),
                                child: Text(
                                  s.label,
                                  style: textTheme.labelMedium?.copyWith(
                                    color: selected
                                        ? colorScheme.primary
                                        : colorScheme.onSurfaceVariant,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ),
                          );
                        }).toList(),
                      ),
                    ],
                  ),
                  Column(
                    children: <Widget>[
                      const SizedBox(height: NeoConstants.gutterMd),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: colorScheme.surface,
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(
                            color: colorScheme.outlineVariant
                                .withValues(alpha: 0.55),
                          ),
                        ),
                        child: Text(
                          _voiceState.statusText,
                          style: textTheme.bodySmall?.copyWith(
                            color: _voiceState == VoiceOrbState.idle
                                ? colorScheme.onSurfaceVariant
                                : colorScheme.primary,
                          ),
                        ),
                      ),
                      const SizedBox(height: NeoConstants.gutterLg),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: <Widget>[
                          NeoCircleIconButton(
                            icon: Icons.keyboard_rounded,
                            tooltip: 'Switch to keyboard chat',
                            onPressed: () => context.push(AppRoutes.chat),
                          ),
                          const SizedBox(width: NeoConstants.gutterXl),
                          Container(
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: colorScheme.surface,
                              border: Border.all(
                                color: colorScheme.primary.withValues(
                                  alpha: _voiceState == VoiceOrbState.idle
                                      ? 0.35
                                      : 0.85,
                                ),
                              ),
                            ),
                            child: Material(
                              color: colorScheme.primary,
                              shape: const CircleBorder(),
                              child: InkWell(
                                onTap: _handleMicTap,
                                customBorder: const CircleBorder(),
                                child: Tooltip(
                                  message: 'Start voice assistant',
                                  child: SizedBox(
                                    width: 64,
                                    height: 64,
                                    child: Icon(
                                      _voiceState == VoiceOrbState.listening
                                          ? Icons.graphic_eq_rounded
                                          : Icons.mic_rounded,
                                      size: 28,
                                      color: colorScheme.onPrimary,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: NeoConstants.gutterXl),
                          NeoCircleIconButton(
                            icon: Icons.history_rounded,
                            tooltip: 'Voice history',
                            onPressed: () =>
                                _setVoiceState(VoiceOrbState.completed),
                          ),
                        ],
                      ),
                      const SizedBox(height: NeoConstants.gutterLg),
                      Row(
                        children: <Widget>[
                          Expanded(
                            child: NeoPrimaryPillButton(
                              label: 'Sign Up',
                              height: 48,
                              onPressed: () => context.push(AppRoutes.signup),
                            ),
                          ),
                          const SizedBox(width: NeoConstants.gutterSm),
                          Expanded(
                            child: NeoSecondaryPillButton(
                              label: 'Sign In',
                              height: 48,
                              onPressed: () => context.push(AppRoutes.login),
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
    );
  }
}
