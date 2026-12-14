import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/constants/neo_constants.dart';
import '../../../core/routes/app_routes.dart';
import '../../../core/theme/neo_colors.dart';
import '../../../services/api/chat_api_service.dart';
import '../../../services/api/permission_service.dart';
import '../../../services/automation/automation_service.dart';
import '../../../services/voice/voice_service.dart';
import '../../../shared/widgets/neo_action_card.dart';
import '../../../shared/widgets/neo_brand_pill.dart';
import '../../../shared/widgets/neo_scaffold_frame.dart';
import '../../../shared/widgets/neo_tunnel_dialog.dart';
import '../widgets/voice_orb_stage.dart';
import '../widgets/voice_waveform.dart';

/// ChatGPT / Siri style NEO AI Voice Assistant powered by continuous Speech-to-Text,
/// PHP + MySQL automation orchestration, in-app/external navigation, back navigation, and TTS.
class VoiceOrbScreen extends ConsumerStatefulWidget {
  const VoiceOrbScreen({super.key});

  @override
  ConsumerState<VoiceOrbScreen> createState() => _VoiceOrbScreenState();
}

class _VoiceOrbScreenState extends ConsumerState<VoiceOrbScreen> {
  final TextEditingController _commandController = TextEditingController();
  final List<Map<String, String>> _history = <Map<String, String>>[];

  VoiceOrbState _voiceState = VoiceOrbState.idle;
  NeoVoiceLocale _selectedLocale = NeoVoiceLocale.auto;
  bool _handsFreeLoop = true;
  bool _userStoppedSession = false;

  String _transcript = '';
  String _replyText = '';
  String? _statusOverride;
  String? _errorText;
  bool _isTunnelError = false;

  AgentActionModel? _activeAction;
  String? _actionStatusText;
  bool _actionApproved = false;
  bool _actionRejected = false;
  bool _actionRunning = false;

  bool _turnInFlight = false;
  bool _submittedCurrentSpeech = false;
  Timer? _idleResetTimer;
  Timer? _autoRelistenTimer;

  @override
  void dispose() {
    _idleResetTimer?.cancel();
    _autoRelistenTimer?.cancel();
    _commandController.dispose();
    super.dispose();
  }

  Future<void> _handleMicTap() async {
    _idleResetTimer?.cancel();
    _autoRelistenTimer?.cancel();

    if (_voiceState == VoiceOrbState.listening) {
      _userStoppedSession = true;
      await ref.read(voiceServiceProvider).stopListening();
      if (_transcript.trim().isNotEmpty && !_submittedCurrentSpeech) {
        await _submitVoiceTurn(_transcript, allowContinueLoop: false);
      } else if (mounted) {
        setState(() {
          _voiceState = VoiceOrbState.idle;
          _statusOverride = 'Tap orb to talk';
        });
      }
      return;
    }

    if (_voiceState == VoiceOrbState.speaking) {
      _userStoppedSession = true;
      await ref.read(voiceServiceProvider).stopSpeaking();
      if (mounted) {
        setState(() {
          _voiceState = VoiceOrbState.idle;
          _statusOverride = 'Stopped. Tap orb to talk';
        });
      }
      return;
    }

    if (_voiceState == VoiceOrbState.processing || _turnInFlight) {
      return;
    }

    _userStoppedSession = false;
    await _beginListening();
  }

  Future<void> _beginListening() async {
    if (!kIsWeb) {
      final MicPermissionResult perm =
          await ref.read(permissionServiceProvider).requestMicrophone();
      if (!mounted) {
        return;
      }
      if (perm == MicPermissionResult.denied ||
          perm == MicPermissionResult.permanentlyDenied) {
        setState(() {
          _errorText =
              'Microphone permission denied. Allow mic access or type a command below.';
        });
        return;
      }
    }

    _submittedCurrentSpeech = false;
    setState(() {
      _voiceState = VoiceOrbState.listening;
      _transcript = '';
      _replyText = '';
      _errorText = null;
      _isTunnelError = false;
      _statusOverride = 'Listening... Speak now';
      _activeAction = null;
      _actionStatusText = null;
      _actionApproved = false;
      _actionRejected = false;
    });

    final bool started = await ref.read(voiceServiceProvider).startListening(
      locale: _selectedLocale,
      onTranscript: (String words, bool isFinal) {
        if (!mounted) {
          return;
        }
        setState(() => _transcript = words);
        if (isFinal && words.trim().isNotEmpty && !_submittedCurrentSpeech) {
          unawaited(_submitVoiceTurn(words, allowContinueLoop: true));
        }
      },
      onStatus: (String status) {
        if (!mounted) {
          return;
        }
        if ((status == 'done' || status == 'notListening') &&
            _voiceState == VoiceOrbState.listening &&
            !_submittedCurrentSpeech) {
          if (_transcript.trim().isNotEmpty) {
            unawaited(_submitVoiceTurn(_transcript, allowContinueLoop: true));
          } else {
            setState(() {
              _voiceState = VoiceOrbState.idle;
              _statusOverride = 'Tap orb to talk';
            });
          }
        }
      },
      onError: (String message) {
        if (!mounted || _submittedCurrentSpeech) {
          return;
        }
        setState(() {
          _voiceState = VoiceOrbState.idle;
          _statusOverride = 'Tap orb to talk';
          _errorText = message == 'error_no_match'
              ? 'Did not catch that clearly. Please speak again or type below.'
              : 'Voice input unavailable ($message). You can type commands below.';
        });
      },
    );

    if (!started && mounted) {
      setState(() {
        _voiceState = VoiceOrbState.idle;
        _statusOverride = 'Tap orb to talk';
      });
    }
  }

  bool _isStopPhrase(String text) {
    final String lower = text.toLowerCase().trim();
    return lower == 'stop' ||
        lower == 'cancel' ||
        lower == 'bye' ||
        lower == 'exit' ||
        lower == 'stop listening' ||
        lower == 'podhum' ||
        lower == 'niruthu';
  }

  Future<void> _submitVoiceTurn(
    String rawInput, {
    required bool allowContinueLoop,
  }) async {
    final String prompt = rawInput.trim();
    if (prompt.isEmpty || _turnInFlight) {
      return;
    }

    if (_isStopPhrase(prompt)) {
      _userStoppedSession = true;
      await ref.read(voiceServiceProvider).stopListening();
      if (!mounted) {
        return;
      }
      setState(() {
        _transcript = prompt;
        _voiceState = VoiceOrbState.idle;
        _statusOverride = 'Conversation paused. Tap orb to talk.';
      });
      return;
    }

    _submittedCurrentSpeech = true;
    _turnInFlight = true;
    _idleResetTimer?.cancel();
    _autoRelistenTimer?.cancel();

    await ref.read(voiceServiceProvider).stopListening();
    if (!mounted) {
      return;
    }

    setState(() {
      _transcript = prompt;
      _voiceState = VoiceOrbState.processing;
      _statusOverride = 'Thinking & preparing action...';
      _errorText = null;
      _isTunnelError = false;
      _activeAction = null;
      _actionStatusText = null;
      _actionApproved = false;
      _actionRejected = false;
    });

    final List<Map<String, String>> recentHistory = _history.length > 10
        ? _history.sublist(_history.length - 10)
        : List<Map<String, String>>.from(_history);

    final ChatApiResponse response = await ref
        .read(chatApiServiceProvider)
        .sendAgentTurn(
          prompt,
          history: recentHistory,
          language: _selectedLocale == NeoVoiceLocale.tamil
              ? 'ta-IN'
              : _selectedLocale == NeoVoiceLocale.english
                  ? 'en-IN'
                  : 'auto',
          source: 'voice',
        );

    _turnInFlight = false;
    if (!mounted) {
      return;
    }

    if (!response.success) {
      setState(() {
        _voiceState = VoiceOrbState.idle;
        _statusOverride = 'Tap orb to talk';
        _errorText = response.message;
        _isTunnelError = response.isTunnelError;
      });
      return;
    }

    _history.add(<String, String>{'role': 'user', 'content': prompt});
    _history.add(<String, String>{'role': 'assistant', 'content': response.message});

    final AgentActionModel? action = response.action;
    AutomationExecutionResult? execResult;

    setState(() {
      _replyText = response.message;
      _activeAction = action;
      _voiceState = VoiceOrbState.speaking;
      _statusOverride = 'Speaking... (tap orb to stop)';
    });

    if (action != null && !action.requiresApproval) {
      execResult =
          await ref.read(automationServiceProvider).executeAction(action);
      if (mounted) {
        setState(() {
          _actionStatusText = execResult!.message;
          _actionApproved = execResult.executed;
        });
      }
    }

    final String speakText =
        (response.spokenReply ?? response.message).trim();

    if (execResult?.navigateRoute != null) {
      final String targetRoute = execResult!.navigateRoute!;
      unawaited(
        ref.read(voiceServiceProvider).speak(
              speakText,
              languageCode: response.detectedLang ?? 'en-IN',
            ),
      );
      if (targetRoute == 'open_history') {
        setState(() {
          _voiceState = VoiceOrbState.idle;
          _statusOverride = 'Tap orb to talk';
        });
        await _openSavedActionsSheet();
        return;
      }
      if (targetRoute != AppRoutes.voiceOrb) {
        await Future<void>.delayed(const Duration(milliseconds: 350));
        if (mounted) {
          context.go(targetRoute);
        }
        return;
      }
    }

    await ref.read(voiceServiceProvider).speak(
          speakText,
          languageCode: response.detectedLang ?? 'en-IN',
        );

    if (!mounted) {
      return;
    }

    if (allowContinueLoop && _handsFreeLoop && !_userStoppedSession) {
      setState(() {
        _voiceState = VoiceOrbState.completed;
        _statusOverride = 'Listening again...';
      });
      _autoRelistenTimer = Timer(const Duration(milliseconds: 450), () {
        if (mounted && _handsFreeLoop && !_userStoppedSession && !_turnInFlight) {
          unawaited(_beginListening());
        }
      });
      return;
    }

    setState(() {
      _voiceState = VoiceOrbState.completed;
      _statusOverride = 'Ready';
    });

    _idleResetTimer = Timer(const Duration(milliseconds: 1600), () {
      if (mounted && _voiceState == VoiceOrbState.completed) {
        setState(() {
          _voiceState = VoiceOrbState.idle;
          _statusOverride = null;
        });
      }
    });
  }

  Future<void> _approveActiveAction() async {
    final AgentActionModel? action = _activeAction;
    if (action == null || _actionRunning) {
      return;
    }
    setState(() => _actionRunning = true);
    final AutomationExecutionResult result = await ref
        .read(automationServiceProvider)
        .executeAction(action, userApproved: true);
    if (!mounted) {
      return;
    }
    setState(() {
      _actionRunning = false;
      _actionApproved = result.executed;
      _actionStatusText = result.message;
    });
  }

  Future<void> _rejectActiveAction() async {
    final AgentActionModel? action = _activeAction;
    if (action == null || _actionRunning) {
      return;
    }
    setState(() => _actionRunning = true);
    await ref.read(automationServiceProvider).rejectAction(action);
    if (!mounted) {
      return;
    }
    setState(() {
      _actionRunning = false;
      _actionRejected = true;
      _actionStatusText = 'Action cancelled.';
    });
  }

  Future<void> _openSavedActionsSheet() async {
    final List<AgentActionModel> actions =
        await ref.read(chatApiServiceProvider).fetchSavedActions(limit: 20);
    if (!mounted) {
      return;
    }
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (BuildContext sheetContext) {
        final TextTheme textTheme = Theme.of(sheetContext).textTheme;
        final ColorScheme colorScheme = Theme.of(sheetContext).colorScheme;
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  'Recent Voice Automations & Reminders',
                  style: textTheme.titleMedium,
                ),
                const SizedBox(height: 12),
                if (actions.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 20),
                    child: Text(
                      'No saved voice actions yet. Try saying "Remind me to buy milk" or "Open YouTube".',
                      style: textTheme.bodyMedium?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                  )
                else
                  Flexible(
                    child: ListView.separated(
                      shrinkWrap: true,
                      itemCount: actions.length,
                      separatorBuilder: (_, _) => const Divider(height: 14),
                      itemBuilder: (BuildContext _, int index) {
                        final AgentActionModel item = actions[index];
                        return ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          leading: Icon(
                            item.name == 'create_reminder'
                                ? Icons.alarm_rounded
                                : Icons.bolt_rounded,
                            color: colorScheme.primary,
                          ),
                          title: Text(item.title),
                          subtitle: item.subtitle.isNotEmpty
                              ? Text(item.subtitle)
                              : null,
                          trailing: Text(
                            item.executionStatus,
                            style: textTheme.labelSmall?.copyWith(
                              color: colorScheme.onSurfaceVariant,
                            ),
                          ),
                        );
                      },
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  void _submitTypedCommand() {
    final String text = _commandController.text.trim();
    if (text.isEmpty || _turnInFlight) {
      return;
    }
    _commandController.clear();
    _userStoppedSession = false;
    unawaited(_submitVoiceTurn(text, allowContinueLoop: false));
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

          final Widget localeChips = Wrap(
            spacing: 6,
            runSpacing: 6,
            alignment: WrapAlignment.center,
            children: <Widget>[
              ...NeoVoiceLocale.values.map((NeoVoiceLocale loc) {
                final bool selected = loc == _selectedLocale;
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
                    onTap: () => setState(() => _selectedLocale = loc),
                    customBorder: const StadiumBorder(),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 6,
                      ),
                      child: Text(
                        loc.label,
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
              }),
              Material(
                color: _handsFreeLoop
                    ? colorScheme.surfaceContainerHigh
                    : colorScheme.surface,
                shape: StadiumBorder(
                  side: BorderSide(
                    color: _handsFreeLoop
                        ? colorScheme.primary.withValues(alpha: 0.65)
                        : colorScheme.outlineVariant.withValues(alpha: 0.5),
                  ),
                ),
                child: InkWell(
                  onTap: () => setState(() => _handsFreeLoop = !_handsFreeLoop),
                  customBorder: const StadiumBorder(),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 6,
                    ),
                    child: Text(
                      _handsFreeLoop ? 'Hands-Free: ON' : 'Hands-Free: OFF',
                      style: textTheme.labelMedium?.copyWith(
                        color: _handsFreeLoop
                            ? accentText
                            : colorScheme.onSurfaceVariant,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          );

          final Widget? transcriptPanel = (_transcript.isNotEmpty ||
                  _replyText.isNotEmpty ||
                  _errorText != null ||
                  _activeAction != null)
              ? Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: colorScheme.surface,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: colorScheme.outlineVariant.withValues(alpha: 0.55),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      if (_transcript.isNotEmpty)
                        Text(
                          'You: $_transcript',
                          style: textTheme.bodySmall?.copyWith(
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                      if (_replyText.isNotEmpty) ...<Widget>[
                        if (_transcript.isNotEmpty) const SizedBox(height: 6),
                        Text(_replyText, style: textTheme.bodyMedium),
                      ],
                      if (_errorText != null) ...<Widget>[
                        if (_transcript.isNotEmpty) const SizedBox(height: 6),
                        Text(
                          _errorText!,
                          style: textTheme.bodySmall?.copyWith(
                            color: colorScheme.error,
                          ),
                        ),
                        if (_isTunnelError) ...<Widget>[
                          const SizedBox(height: 8),
                          OutlinedButton.icon(
                            onPressed: () async {
                              final bool ok = await showUpdateAiTunnelDialog(
                                context,
                                ref,
                              );
                              if (ok && mounted) {
                                setState(() {
                                  _errorText = null;
                                  _isTunnelError = false;
                                  _statusOverride =
                                      'Connected! Tap orb to talk.';
                                });
                              }
                            },
                            icon: const Icon(Icons.link_rounded, size: 16),
                            label: const Text('Fix AI Tunnel URL'),
                          ),
                        ],
                      ],
                      if (_activeAction != null)
                        NeoActionCard(
                          action: _activeAction!,
                          statusMessage: _actionStatusText,
                          isApproved: _actionApproved,
                          isRejected: _actionRejected,
                          isRunning: _actionRunning,
                          onApprove: _approveActiveAction,
                          onReject: _rejectActiveAction,
                          onOpenAgain: () => unawaited(
                            ref.read(automationServiceProvider).executeAction(
                                  _activeAction!,
                                  userApproved: true,
                                ),
                          ),
                        ),
                    ],
                  ),
                )
              : null;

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
                  _statusOverride ?? _voiceState.statusText,
                  style: textTheme.bodySmall?.copyWith(
                    color: _voiceState == VoiceOrbState.idle
                        ? colorScheme.onSurfaceVariant
                        : accentText,
                  ),
                ),
              ),
              const SizedBox(height: NeoConstants.gutterSm),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: colorScheme.surface,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(
                    color: colorScheme.outlineVariant.withValues(alpha: 0.5),
                  ),
                ),
                child: Row(
                  children: <Widget>[
                    Expanded(
                      child: TextField(
                        controller: _commandController,
                        textInputAction: TextInputAction.send,
                        onSubmitted: (_) => _submitTypedCommand(),
                        style: textTheme.bodySmall,
                        decoration: const InputDecoration(
                          hintText:
                              'Try: "Open Chat", "Navigate to Chennai", or ask anything',
                          border: InputBorder.none,
                          isDense: true,
                        ),
                      ),
                    ),
                    IconButton(
                      onPressed: _turnInFlight ? null : _submitTypedCommand,
                      icon: Icon(
                        Icons.send_rounded,
                        size: 18,
                        color: accentText,
                      ),
                      tooltip: 'Run voice command',
                    ),
                  ],
                ),
              ),
              const SizedBox(height: NeoConstants.gutterMd),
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
                            message: _voiceState == VoiceOrbState.listening
                                ? 'Stop listening'
                                : _voiceState == VoiceOrbState.speaking
                                    ? 'Stop speaking'
                                    : 'Start voice assistant',
                            child: SizedBox(
                              width: 64,
                              height: 64,
                              child: Icon(
                                _voiceState == VoiceOrbState.listening
                                    ? Icons.stop_rounded
                                    : _voiceState == VoiceOrbState.speaking
                                        ? Icons.volume_up_rounded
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
                      tooltip: 'Saved reminders & automations',
                      onPressed: _openSavedActionsSheet,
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
                                      const BoxConstraints(maxWidth: 440),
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
                                        localeChips,
                                        if (transcriptPanel != null) ...<Widget>[
                                          const SizedBox(
                                            height: NeoConstants.gutterMd,
                                          ),
                                          transcriptPanel,
                                        ],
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
                            localeChips,
                            if (transcriptPanel != null) ...<Widget>[
                              const SizedBox(height: NeoConstants.gutterMd),
                              transcriptPanel,
                            ],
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
