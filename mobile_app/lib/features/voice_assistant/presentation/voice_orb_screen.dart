import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/constants/neo_constants.dart';
import '../../../core/routes/app_routes.dart';
import '../../../core/theme/neo_colors.dart';
import '../../../services/api/permission_service.dart';
import '../../../shared/widgets/neo_brand_pill.dart';
import '../../../shared/widgets/neo_scaffold_frame.dart';
import '../widgets/voice_orb_stage.dart';
import '../widgets/voice_waveform.dart';

/// Screen 2: Splash Screen – Voice Orb.
/// Signature animated NEO AI voice interface with back navigation, 5 states
/// (Idle, Listening, Processing, Speaking, Completed), audio waveform, and 3-button dock.
class VoiceOrbScreen extends ConsumerStatefulWidget {
  const VoiceOrbScreen({super.key});

  @override
  ConsumerState<VoiceOrbScreen> createState() => _VoiceOrbScreenState();
}

class _VoiceOrbScreenState extends ConsumerState<VoiceOrbScreen> {
  VoiceOrbState _voiceState = VoiceOrbState.idle;
  Timer? _autoAdvanceTimer;

  @override
  void dispose() {
    _autoAdvanceTimer?.cancel();
    super.dispose();
  }

  /// Sets the orb state and schedules Figma `AFTER_DELAY` progression
  /// (`Listening -> Processing -> Speaking -> Completed -> Idle`) when [autoChain]
  /// is enabled.
  void _setVoiceState(VoiceOrbState next, {bool autoChain = false}) {
    _autoAdvanceTimer?.cancel();
    setState(() => _voiceState = next);

    if (next == VoiceOrbState.completed) {
      _autoAdvanceTimer = Timer(const Duration(milliseconds: 1600), () {
        if (mounted && _voiceState == VoiceOrbState.completed) {
          setState(() => _voiceState = VoiceOrbState.idle);
        }
      });
      return;
    }

    if (!autoChain) {
      return;
    }

    final (Duration delay, VoiceOrbState? followUp) = switch (next) {
      VoiceOrbState.listening => (
          const Duration(milliseconds: 2200),
          VoiceOrbState.processing,
        ),
      VoiceOrbState.processing => (
          const Duration(milliseconds: 1800),
          VoiceOrbState.speaking,
        ),
      VoiceOrbState.speaking => (
          const Duration(milliseconds: 2200),
          VoiceOrbState.completed,
        ),
      _ => (Duration.zero, null),
    };

    if (followUp != null) {
      _autoAdvanceTimer = Timer(delay, () {
        if (mounted) {
          _setVoiceState(followUp, autoChain: true);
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
      _setVoiceState(VoiceOrbState.listening, autoChain: true);
      return;
    }

    final int nextIndex =
        (_voiceState.index + 1) % VoiceOrbState.values.length;
    final VoiceOrbState next = VoiceOrbState.values[nextIndex];
    _setVoiceState(
      next,
      autoChain: next == VoiceOrbState.listening ||
          next == VoiceOrbState.processing ||
          next == VoiceOrbState.speaking,
    );
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme colorScheme = Theme.of(context).colorScheme;
    final TextTheme textTheme = Theme.of(context).textTheme;
    final Color accentText = NeoColors.accentTextFor(context);

    return NeoScaffoldFrame(
      useWarmLightGradient: true,
      padding: const EdgeInsets.symmetric(
        horizontal: NeoConstants.pageMargin,
        vertical: NeoConstants.gutterMd,
      ),
      child: LayoutBuilder(
        builder: (BuildContext context, BoxConstraints constraints) {
          final bool isLaptop = constraints.maxWidth >= 820;

          final Widget stateChips = Wrap(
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
                        : colorScheme.outlineVariant.withValues(alpha: 0.5),
                  ),
                ),
                child: InkWell(
                  onTap: () => _setVoiceState(
                    s,
                    autoChain: s == VoiceOrbState.listening ||
                        s == VoiceOrbState.processing ||
                        s == VoiceOrbState.speaking,
                  ),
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
                            ? accentText
                            : colorScheme.onSurfaceVariant,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              );
            }).toList(),
          );

          final Widget statusAndDock = Column(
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
                    color: colorScheme.outlineVariant.withValues(alpha: 0.55),
                  ),
                ),
                child: Text(
                  _voiceState.statusText,
                  style: textTheme.bodySmall?.copyWith(
                    color: _voiceState == VoiceOrbState.idle
                        ? colorScheme.onSurfaceVariant
                        : accentText,
                  ),
                ),
              ),
              const SizedBox(height: NeoConstants.gutterLg),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: <Widget>[
                    NeoCircleIconButton(
                      icon: Icons.keyboard_rounded,
                      tooltip: 'Switch to keyboard chat',
                      onPressed: () => context.go(AppRoutes.chat),
                    ),
                    SizedBox(
                      width: constraints.maxWidth < 260
                          ? NeoConstants.gutterMd
                          : NeoConstants.gutterXl,
                    ),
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
                    SizedBox(
                      width: constraints.maxWidth < 260
                          ? NeoConstants.gutterMd
                          : NeoConstants.gutterXl,
                    ),
                    NeoCircleIconButton(
                      icon: Icons.history_rounded,
                      tooltip: 'Voice history',
                      onPressed: () => _setVoiceState(VoiceOrbState.completed),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: NeoConstants.gutterSm),
            ],
          );

          return SingleChildScrollView(
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: constraints.maxHeight),
              child: isLaptop
                  ? Column(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: <Widget>[
                        const NeoBackHeader(fallbackRoute: AppRoutes.welcome),
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 24,
                            vertical: 16,
                          ),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.center,
                            children: <Widget>[
                              Expanded(
                                flex: 6,
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: <Widget>[
                                    VoiceOrbStage(
                                      size: 288,
                                      state: _voiceState,
                                      onTapOrb: _handleMicTap,
                                    ),
                                    const SizedBox(height: NeoConstants.gutterSm),
                                    VoiceWaveform(state: _voiceState),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 36),
                              Expanded(
                                flex: 5,
                                child: ConstrainedBox(
                                  constraints:
                                      const BoxConstraints(maxWidth: 380),
                                  child: Container(
                                    padding: const EdgeInsets.all(24),
                                    decoration: BoxDecoration(
                                      color: colorScheme.surface
                                          .withValues(alpha: 0.72),
                                      borderRadius: BorderRadius.circular(
                                        NeoConstants.radiusXl,
                                      ),
                                      border: Border.all(
                                        color: colorScheme.outlineVariant
                                            .withValues(alpha: 0.55),
                                      ),
                                    ),
                                    child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      children: <Widget>[
                                        Text(
                                          'NEO Voice Assistant',
                                          style: textTheme.headlineSmall,
                                        ),
                                        const SizedBox(height: 16),
                                        stateChips,
                                        statusAndDock,
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 12),
                      ],
                    )
                  : Column(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: <Widget>[
                        Column(
                          children: <Widget>[
                            const NeoBackHeader(
                              fallbackRoute: AppRoutes.welcome,
                            ),
                            const SizedBox(height: NeoConstants.gutterSm),
                            VoiceOrbStage(
                              state: _voiceState,
                              onTapOrb: _handleMicTap,
                            ),
                            const SizedBox(height: NeoConstants.gutterSm),
                            VoiceWaveform(state: _voiceState),
                            const SizedBox(height: NeoConstants.gutterMd),
                            stateChips,
                          ],
                        ),
                        statusAndDock,
                      ],
                    ),
            ),
          );
        },
      ),
    );
  }
}
