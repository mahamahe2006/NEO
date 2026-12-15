import 'dart:async';
import 'dart:math' as math;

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
import '../../../services/automation/phone_automation_service.dart';
import '../../../services/neo_action_handler.dart';
import '../../../services/voice/voice_service.dart';
import '../../../shared/widgets/neo_action_card.dart';
import '../../../shared/widgets/neo_brand_pill.dart';
import '../../../shared/widgets/neo_scaffold_frame.dart';
import '../../../shared/widgets/neo_tunnel_dialog.dart';
import '../../chat/widgets/contact_disambiguation_card.dart';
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
  final NeoVoiceLocale _selectedLocale = NeoVoiceLocale.english;
  final bool _handsFreeLoop = true;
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
  bool _needsAccessibilitySetup = false;
  PendingContactSelection? _pendingContactSelection;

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
      await ref.read(voiceServiceProvider).stopSpeaking();
      if (_isPendingApproval || _pendingContactSelection != null) {
        _userStoppedSession = false;
        await _beginListening();
        return;
      }
      _userStoppedSession = true;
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
    final bool keepPendingApproval = _isPendingApproval;
    setState(() {
      _voiceState = VoiceOrbState.listening;
      _transcript = '';
      _errorText = null;
      _isTunnelError = false;
      _statusOverride = keepPendingApproval
          ? 'Listening for "Approve" or "Cancel"...'
          : 'Listening... Speak now';
      if (!keepPendingApproval) {
        _replyText = '';
        _activeAction = null;
        _actionStatusText = null;
        _actionApproved = false;
        _actionRejected = false;
      }
    });

    final bool started = await ref.read(voiceServiceProvider).startListening(
      locale: _selectedLocale,
      onTranscript: (String words, bool isFinal) {
        if (!mounted) {
          return;
        }
        setState(() => _transcript = words);
        if (!_submittedCurrentSpeech &&
            words.trim().isNotEmpty &&
            (isFinal ||
                (_isPendingApproval &&
                    (_isApprovalPhrase(words) || _isRejectionPhrase(words))))) {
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
        final String lower = message.toLowerCase();
        if (lower.contains('speech_timeout') || lower.contains('no_match')) {
          setState(() {
            _voiceState = VoiceOrbState.idle;
            _errorText = null;
            _statusOverride = lower.contains('speech_timeout')
                ? "Didn't hear speech — tap orb and speak."
                : "Didn't catch that — tap orb and try again.";
          });
          return;
        }
        setState(() {
          _voiceState = VoiceOrbState.idle;
          _statusOverride = 'Tap orb to talk';
          _errorText = 'Voice input unavailable ($message). You can type commands below.';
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

  bool get _isPendingApproval =>
      _activeAction != null &&
      _activeAction!.requiresApproval &&
      !_actionApproved &&
      !_actionRejected &&
      !_actionRunning;

  bool _isApprovalPhrase(String text) {
    final String lower = text
        .toLowerCase()
        .replaceAll(RegExp(r'[^\w\s]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    return RegExp(
      r'\b(approve|approved|confirm|proceed|yes|ok|okay|pannu|pogu|seri|sari|aama|haan)\b',
    ).hasMatch(lower) ||
        lower == 'run' ||
        lower == 'run it' ||
        lower == 'do it' ||
        lower == 'send' ||
        lower == 'send it' ||
        lower == 'go' ||
        lower == 'go ahead';
  }

  bool _isRejectionPhrase(String text) {
    final String lower = text
        .toLowerCase()
        .replaceAll(RegExp(r'[^\w\s]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    return RegExp(
      r'\b(cancel|reject|rejected|abort|venda|vendam|venam|illa|pogakudathu|niruthu)\b',
    ).hasMatch(lower) ||
        lower == 'no' ||
        lower == 'nope' ||
        lower == 'stop' ||
        lower == 'dont' ||
        lower == 'do not' ||
        lower == 'poga vendam';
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

    if (_pendingContactSelection != null) {
      await _handleVoiceDisambiguationReply(prompt);
      return;
    }

    if (_isPendingApproval) {
      if (_isApprovalPhrase(prompt)) {
        _submittedCurrentSpeech = true;
        await ref.read(voiceServiceProvider).stopListening();
        if (!mounted) {
          return;
        }
        setState(() {
          _transcript = prompt;
          _voiceState = VoiceOrbState.processing;
          _statusOverride = 'Approved — running action...';
        });
        await _approveActiveAction();
        return;
      }

      if (_isRejectionPhrase(prompt)) {
        _submittedCurrentSpeech = true;
        await ref.read(voiceServiceProvider).stopListening();
        if (!mounted) {
          return;
        }
        setState(() {
          _transcript = prompt;
          _voiceState = VoiceOrbState.idle;
          _statusOverride = 'Cancelled — did not run.';
        });
        await _rejectActiveAction();
        await ref.read(voiceServiceProvider).playReplyAudio(
              'Cancelled. Action will not run.',
              languageCode: 'en-IN',
            );
        return;
      }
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
      _pendingContactSelection = null;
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
              : 'en-IN',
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
          if (execResult.needsDisambiguation &&
              execResult.pendingContactSelection != null) {
            _pendingContactSelection = execResult.pendingContactSelection;
            _replyText = execResult.message;
          }
        });
      }
    }

    final bool needsContactPick = _pendingContactSelection != null;
    final bool needsVoiceApproval =
        !needsContactPick && action != null && action.requiresApproval;
    final String baseSpeakText = ChatApiService.cleanDisplayReply(
      needsContactPick
          ? _pendingContactSelection == null
              ? (response.spokenReply ?? response.message)
              : execResult!.message
          : (response.spokenReply ?? response.message),
    );
    final String speakText = needsVoiceApproval
        ? '$baseSpeakText Say Approve to run, or Cancel to stop.'
        : baseSpeakText;

    if (execResult?.navigateRoute != null) {
      final String targetRoute = execResult!.navigateRoute!;
      unawaited(
        ref.read(voiceServiceProvider).playReplyAudio(
              speakText,
              audioBase64: response.audioBase64,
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

    await ref.read(voiceServiceProvider).playReplyAudio(
          speakText,
          audioBase64: response.audioBase64,
          languageCode: response.detectedLang ?? 'en-IN',
        );

    if (!mounted) {
      return;
    }

    if (needsContactPick) {
      setState(() {
        _voiceState = VoiceOrbState.completed;
        _statusOverride = 'Say a contact name/number or tap a card';
      });
      if (!_userStoppedSession) {
        _autoRelistenTimer = Timer(const Duration(milliseconds: 650), () {
          if (mounted &&
              _pendingContactSelection != null &&
              !_userStoppedSession &&
              !_turnInFlight) {
            unawaited(_beginListening());
          }
        });
      }
      return;
    }

    if (needsVoiceApproval) {
      setState(() {
        _voiceState = VoiceOrbState.completed;
        _statusOverride = 'Waiting for approval — say "Approve" or "Cancel"';
      });
      if (!_userStoppedSession) {
        _autoRelistenTimer = Timer(const Duration(milliseconds: 650), () {
          if (mounted &&
              _isPendingApproval &&
              !_userStoppedSession &&
              !_turnInFlight) {
            unawaited(_beginListening());
          }
        });
      }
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
    if (result.needsDisambiguation && result.pendingContactSelection != null) {
      setState(() {
        _actionRunning = false;
        _pendingContactSelection = result.pendingContactSelection;
        _replyText = result.message;
        _actionStatusText = result.message;
        _voiceState = VoiceOrbState.completed;
        _statusOverride = 'Say a contact name/number or tap a card';
      });
      await ref.read(voiceServiceProvider).playReplyAudio(
            result.message,
            languageCode: 'en-IN',
          );
      if (mounted && !_userStoppedSession) {
        _autoRelistenTimer = Timer(const Duration(milliseconds: 650), () {
          if (mounted &&
              _pendingContactSelection != null &&
              !_userStoppedSession &&
              !_turnInFlight) {
            unawaited(_beginListening());
          }
        });
      }
      return;
    }
    setState(() {
      _actionRunning = false;
      _actionApproved = result.executed;
      _actionStatusText = result.message;
      _needsAccessibilitySetup = result.requiresAccessibilitySetup;
      _voiceState = VoiceOrbState.idle;
      _statusOverride =
          result.executed ? 'Approved & executed.' : result.message;
    });
    if (result.requiresAccessibilitySetup && mounted) {
      await showEnableAccessibilityDialog(
        context,
        ref.read(phoneAutomationServiceProvider),
      );
      return;
    }
    if (result.navigateRoute != null && mounted) {
      final String targetRoute = result.navigateRoute!;
      if (targetRoute == 'open_history') {
        await _openSavedActionsSheet();
        return;
      }
      if (targetRoute != AppRoutes.voiceOrb) {
        await Future<void>.delayed(const Duration(milliseconds: 250));
        if (mounted) {
          context.go(targetRoute);
        }
        return;
      }
    }
    if (mounted && result.message.trim().isNotEmpty) {
      await ref.read(voiceServiceProvider).playReplyAudio(
            result.executed
                ? 'Approved. ${result.message}'
                : result.message,
            languageCode: 'en-IN',
          );
    }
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

  Future<void> _handleVoiceDisambiguationReply(String prompt) async {
    final PendingContactSelection? pending = _pendingContactSelection;
    if (pending == null) {
      return;
    }
    _submittedCurrentSpeech = true;
    await ref.read(voiceServiceProvider).stopListening();
    if (!mounted) {
      return;
    }

    final ContactFollowUpResolution decision =
        NeoActionHandler.resolveContactSelectionInput(prompt, pending.matches);
    if (decision.isCancel) {
      await _cancelVoiceContactSelection(spokenFeedback: true);
      return;
    }
    if (decision.selected == null) {
      final String clarify =
          'Please say one of the contact names (${pending.matches.map((NeoContactCandidate c) => c.displayName).join(', ')}) or say Cancel.';
      setState(() {
        _transcript = prompt;
        _replyText = clarify;
        _voiceState = VoiceOrbState.speaking;
        _statusOverride = 'Which contact would you like?';
      });
      await ref.read(voiceServiceProvider).playReplyAudio(
            clarify,
            languageCode: 'en-IN',
          );
      if (mounted) {
        setState(() {
          _voiceState = VoiceOrbState.completed;
          _statusOverride = 'Say a contact name/number or tap a card';
        });
        if (!_userStoppedSession) {
          _autoRelistenTimer = Timer(const Duration(milliseconds: 650), () {
            if (mounted &&
                _pendingContactSelection != null &&
                !_userStoppedSession &&
                !_turnInFlight) {
              unawaited(_beginListening());
            }
          });
        }
      }
      return;
    }

    setState(() {
      _transcript = prompt;
      _voiceState = VoiceOrbState.processing;
      _statusOverride = 'Selected ${decision.selected!.displayName}...';
    });
    await _selectVoiceContactCandidate(decision.selected!);
  }

  Future<void> _selectVoiceContactCandidate(
    NeoContactCandidate candidate,
  ) async {
    final PendingContactSelection? pending = _pendingContactSelection;
    if (pending == null) {
      return;
    }
    final AutomationExecutionResult outcome = await ref
        .read(automationServiceProvider)
        .executeSelectedContactAction(pending, candidate);
    if (!mounted) {
      return;
    }

    setState(() {
      _pendingContactSelection = null;
      _replyText = outcome.message;
      _actionApproved = outcome.executed;
      _actionStatusText = outcome.message;
      _voiceState = VoiceOrbState.speaking;
      _statusOverride = outcome.executed ? 'Running...' : outcome.message;
    });

    await ref.read(voiceServiceProvider).playReplyAudio(
          outcome.message,
          languageCode: 'en-IN',
        );
    if (mounted) {
      setState(() {
        _voiceState = VoiceOrbState.idle;
        _statusOverride = outcome.executed ? 'Done' : outcome.message;
      });
    }
  }

  Future<void> _cancelVoiceContactSelection({bool spokenFeedback = true}) async {
    setState(() {
      _pendingContactSelection = null;
      _actionRejected = true;
      _actionStatusText = 'Cancelled. No action was run.';
      _replyText = 'Cancelled. No action was run.';
      _voiceState = VoiceOrbState.idle;
      _statusOverride = 'Cancelled.';
    });
    if (spokenFeedback) {
      await ref.read(voiceServiceProvider).playReplyAudio(
            'Cancelled. Action will not run.',
            languageCode: 'en-IN',
          );
    }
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
          final double orbStageSize = isLaptop
              ? math.min(356.0, math.max(296.0, constraints.maxHeight * 0.48))
              : math.min(
                  316.0,
                  math.min(
                    constraints.maxWidth * 0.86,
                    math.max(216.0, constraints.maxHeight * 0.42),
                  ),
                );
          final String liveStatusLabel = _statusOverride ?? _voiceState.statusText;

          final Widget centeredStatusPill = AnimatedSwitcher(
            duration: const Duration(milliseconds: 220),
            switchInCurve: Curves.easeOutCubic,
            switchOutCurve: Curves.easeInCubic,
            transitionBuilder: (Widget child, Animation<double> animation) {
              return FadeTransition(
                opacity: animation,
                child: SlideTransition(
                  position: Tween<Offset>(
                    begin: const Offset(0, 0.16),
                    end: Offset.zero,
                  ).animate(animation),
                  child: child,
                ),
              );
            },
            child: Container(
              key: ValueKey<String>(liveStatusLabel),
              padding: const EdgeInsets.symmetric(
                horizontal: 18,
                vertical: 9,
              ),
              decoration: BoxDecoration(
                color: colorScheme.surface,
                borderRadius: BorderRadius.circular(999),
                border: Border.all(
                  color: _voiceState == VoiceOrbState.idle
                      ? colorScheme.outlineVariant.withValues(alpha: 0.55)
                      : colorScheme.primary.withValues(alpha: 0.45),
                ),
              ),
              child: Text(
                liveStatusLabel,
                textAlign: TextAlign.center,
                style: textTheme.bodySmall?.copyWith(
                  fontWeight: FontWeight.w500,
                  color: _voiceState == VoiceOrbState.idle
                      ? colorScheme.onSurfaceVariant
                      : accentText,
                ),
              ),
            ),
          );

          final Widget centeredHeroStage = Column(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              VoiceOrbStage(
                size: orbStageSize,
                state: _voiceState,
                onTapOrb: _handleMicTap,
              ),
              const SizedBox(height: NeoConstants.gutterSm),
              VoiceWaveform(state: _voiceState),
              const SizedBox(height: NeoConstants.gutterMd),
              centeredStatusPill,
            ],
          );

          final Widget? transcriptPanel = (_transcript.isNotEmpty ||
                  _replyText.isNotEmpty ||
                  _errorText != null ||
                  _pendingContactSelection != null ||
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
                      if (_pendingContactSelection != null)
                        ContactDisambiguationCard(
                          selection: _pendingContactSelection!,
                          onSelectContact: (NeoContactCandidate c) =>
                              unawaited(_selectVoiceContactCandidate(c)),
                          onCancel: () => unawaited(
                            _cancelVoiceContactSelection(spokenFeedback: false),
                          ),
                        ),
                      if (_activeAction != null &&
                          _pendingContactSelection == null)
                        NeoActionCard(
                          action: _activeAction!,
                          statusMessage: _actionStatusText,
                          isApproved: _actionApproved,
                          isRejected: _actionRejected,
                          isRunning: _actionRunning,
                          needsAccessibilitySetup: _needsAccessibilitySetup,
                          onApprove: _approveActiveAction,
                          onReject: _rejectActiveAction,
                          onOpenAccessibilitySettings: () => unawaited(
                            ref
                                .read(phoneAutomationServiceProvider)
                                .openAccessibilitySettings(),
                          ),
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

          final Widget bottomControlsDock = Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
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
                                child: Center(child: centeredHeroStage),
                              ),
                              const SizedBox(width: 36),
                              Expanded(
                                flex: 5,
                                child: Center(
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
                                          if (transcriptPanel != null) ...<Widget>[
                                            transcriptPanel,
                                            const SizedBox(
                                              height: NeoConstants.gutterMd,
                                            ),
                                          ],
                                          bottomControlsDock,
                                        ],
                                      ),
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
                        const NeoBackHeader(fallbackRoute: AppRoutes.welcome),
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            vertical: NeoConstants.gutterSm,
                          ),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              centeredHeroStage,
                              if (transcriptPanel != null) ...<Widget>[
                                const SizedBox(height: NeoConstants.gutterMd),
                                transcriptPanel,
                              ],
                            ],
                          ),
                        ),
                        bottomControlsDock,
                      ],
                    ),
            ),
          );
        },
      ),
    );
  }
}
