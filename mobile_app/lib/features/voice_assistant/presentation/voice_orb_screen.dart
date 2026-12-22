import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/constants/neo_constants.dart';
import '../../../core/routes/app_routes.dart';
import '../../../core/theme/neo_colors.dart';
import '../../../core/theme/theme_provider.dart';
import '../../../services/api/chat_api_service.dart';
import '../../../services/api/permission_service.dart';
import '../../../services/authentication/auth_service.dart';
import '../../../services/automation/automation_service.dart';
import '../../../services/automation/phone_automation_service.dart';
import '../../../services/neo_action_handler.dart';
import '../../../services/startup/startup_state_service.dart';
import '../../../services/voice/voice_service.dart';
import '../../../shared/widgets/neo_action_card.dart';
import '../../../shared/widgets/neo_brand_pill.dart';
import '../../../shared/widgets/neo_scaffold_frame.dart';
import '../../../shared/widgets/neo_tunnel_dialog.dart';
import '../../chat/widgets/contact_disambiguation_card.dart';
import '../widgets/voice_orb_stage.dart';
import '../widgets/voice_transcript_review_card.dart';
import '../widgets/voice_waveform.dart';

/// ChatGPT / Siri style NEO AI Voice Assistant powered by continuous Speech-to-Text,
/// PHP + MySQL automation orchestration, in-app/external navigation, back navigation, and TTS.
class VoiceOrbScreen extends ConsumerStatefulWidget {
  const VoiceOrbScreen({super.key});

  @override
  ConsumerState<VoiceOrbScreen> createState() => _VoiceOrbScreenState();
}

class _VoiceOrbScreenState extends ConsumerState<VoiceOrbScreen>
    with WidgetsBindingObserver, SingleTickerProviderStateMixin {
  final TextEditingController _commandController = TextEditingController();
  final TextEditingController _reviewController = TextEditingController();
  final FocusNode _reviewFocusNode = FocusNode();
  final ScrollController _pageScrollController = ScrollController();
  final List<Map<String, String>> _history = <Map<String, String>>[];

  late final AnimationController _autoSendController;

  VoiceOrbState _voiceState = VoiceOrbState.idle;
  NeoVoiceLocale get _selectedLocale => ref.read(voiceLocaleProvider);
  String _activeResponseLang = 'en-IN';
  final bool _handsFreeLoop = true;
  bool _userStoppedSession = false;

  String _transcript = '';
  String _pausedTranscriptPrefix = '';
  String _replyText = '';
  String? _statusOverride;
  String? _errorText;
  bool _isTunnelError = false;
  bool _micPermissionDenied = false;

  bool _isReviewingTranscript = false;
  bool _isEditingTranscript = false;
  bool _isListeningPaused = false;
  final bool _autoSendEnabled = true;
  bool _autoSendLocked = false;
  String _preEditTranscript = '';

  AgentActionModel? _activeAction;
  String? _actionStatusText;
  bool _actionApproved = false;
  bool _actionRejected = false;
  bool _actionRunning = false;
  bool _needsAccessibilitySetup = false;
  bool _guestAuthRequiredPrompt = false;
  PendingContactSelection? _pendingContactSelection;

  bool get _isGuestSession =>
      !ref.read(authSessionProvider).isAuthenticated &&
      ref.read(startupStateProvider).isGuestMode;

  static final RegExp _restrictedGuestCommandRegex = RegExp(
    r'^(?:please\s+)?(?:call|dial|phone|ring|remind\s+me|schedule\s+(?:a\s+)?meeting|book\s+(?:a\s+)?meeting|create\s+(?:a\s+)?(?:google\s+)?meet|start\s+(?:a\s+)?(?:google\s+)?meet|show\s+my\s+(?:reminders|contacts|meetings))\b',
    caseSensitive: false,
  );

  bool _isStartingSpeech = false;
  bool _turnInFlight = false;
  bool _submittedCurrentSpeech = false;
  int _speakingCycleId = 0;
  int _requestSequence = 0;
  Timer? _idleResetTimer;
  Timer? _autoRelistenTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _autoSendController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 3),
    )..addStatusListener(_onAutoSendAnimationStatus);
    _reviewFocusNode.addListener(_onReviewFocusChanged);
    _reviewController.addListener(() {
      if (mounted) {
        setState(() {});
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      unawaited(_handleLifecycleInterrupt());
    } else if (state == AppLifecycleState.resumed) {
      unawaited(_handleAppResumed());
    }
  }

  Future<void> _handleAppResumed() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      return;
    }
    if (mounted &&
        ref.read(alwaysOnVoiceProvider) &&
        !_userStoppedSession &&
        !_micPermissionDenied) {
      _autoRelistenTimer?.cancel();
      _autoRelistenTimer = Timer(const Duration(milliseconds: 400), () {
        if (mounted &&
            _handsFreeLoop &&
            !_userStoppedSession &&
            !_turnInFlight &&
            _voiceState != VoiceOrbState.listening) {
          unawaited(_beginListening());
        }
      });
    }
  }

  Future<void> _toggleAlwaysOnMode() async {
    final bool next = !ref.read(alwaysOnVoiceProvider);
    ref.read(alwaysOnVoiceProvider.notifier).setEnabled(next);
    if (next) {
      _userStoppedSession = false;
      ref.read(voiceManualStopProvider.notifier).setStopped(false);
    }

    if (!next) {
      await ref.read(phoneAutomationServiceProvider).stopBackgroundVoiceService();
      if (mounted) {
        setState(() {
          _statusOverride = 'Background AI OFF';
        });
      }
      return;
    }

    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      final PhoneAutomationService phoneAuto = ref.read(
        phoneAutomationServiceProvider,
      );
      final bool overlayAllowed = await phoneAuto.canDrawOverlays();
      if (!overlayAllowed && mounted) {
        await showDialog<void>(
          context: context,
          builder: (BuildContext dialogContext) {
            return AlertDialog(
              title: const Text('Enable Floating NEO Pill'),
              content: const Text(
                'Always-On Voice keeps listening when you switch to WhatsApp, Chrome, or other apps. Allow "Display over other apps" to show the floating NEO pill on top of other tabs.',
              ),
              actions: <Widget>[
                TextButton(
                  onPressed: () => Navigator.of(dialogContext).pop(),
                  child: const Text('Notification Only'),
                ),
                FilledButton(
                  onPressed: () {
                    Navigator.of(dialogContext).pop();
                    unawaited(phoneAuto.openOverlaySettings());
                  },
                  child: const Text('Allow Overlay'),
                ),
              ],
            );
          },
        );
      }
    }

    if (mounted) {
      setState(() {
        _statusOverride = 'Background AI ON — active across apps & tabs';
      });
    }
  }

  Future<void> _handleLifecycleInterrupt() async {
    _idleResetTimer?.cancel();
    _autoRelistenTimer?.cancel();
    _stopAutoSendCountdown(lockEditing: true);
    _speakingCycleId++;

    final VoiceService voice = ref.read(voiceServiceProvider);
    await voice.stopListening();
    await voice.stopSpeaking();

    if (!mounted) {
      return;
    }

    if (_voiceState == VoiceOrbState.listening) {
      final String captured = _reviewController.text.trim();
      if (captured.isNotEmpty) {
        setState(() {
          _transcript = captured;
          _isListeningPaused = true;
          _isReviewingTranscript = true;
          _isEditingTranscript = false;
          _voiceState = VoiceOrbState.completed;
          _statusOverride = 'I heard you say...';
        });
        return;
      }
    }

    if (_voiceState == VoiceOrbState.listening ||
        _voiceState == VoiceOrbState.speaking) {
      setState(() {
        _voiceState = VoiceOrbState.idle;
        _statusOverride = 'Ready to listen';
      });
    }
  }

  void _onReviewFocusChanged() {
    if (_reviewFocusNode.hasFocus && !_isEditingTranscript) {
      _startInlineEdit();
    }
  }

  void _onAutoSendAnimationStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed &&
        mounted &&
        _autoSendEnabled &&
        !_autoSendLocked &&
        !_isEditingTranscript &&
        _isReviewingTranscript &&
        !_isListeningPaused &&
        !_submittedCurrentSpeech &&
        !_turnInFlight) {
      final String corrected = _reviewController.text.trim();
      if (corrected.isNotEmpty) {
        unawaited(_confirmAndSendTranscript(continueHandsFree: true));
      }
    }
  }

  void _stopAutoSendCountdown({bool lockEditing = false}) {
    if (_autoSendController.isAnimating || _autoSendController.value > 0) {
      _autoSendController.stop();
      _autoSendController.reset();
    }
    if (lockEditing) {
      _autoSendLocked = true;
    }
  }

  void _startInlineEdit() {
    if (!mounted) {
      return;
    }
    _stopAutoSendCountdown(lockEditing: true);
    setState(() {
      _preEditTranscript = _reviewController.text;
      _isEditingTranscript = true;
      _statusOverride = 'I heard you say...';
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted &&
          _isEditingTranscript &&
          _reviewFocusNode.canRequestFocus &&
          _reviewFocusNode.context != null) {
        _reviewFocusNode.requestFocus();
      }
    });
  }

  void _saveInlineEdit() {
    if (!mounted) {
      return;
    }
    final String trimmed = _reviewController.text.trim();
    if (trimmed.isEmpty) {
      setState(() {
        _statusOverride = "I couldn't hear you clearly. Please try again.";
      });
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _transcript = trimmed;
      _reviewController.text = trimmed;
      _reviewController.selection = TextSelection.collapsed(
        offset: trimmed.length,
      );
      _isEditingTranscript = false;
      _isListeningPaused = false;
      _autoSendLocked = false;
      _statusOverride = 'I heard you say...';
    });
    if (_autoSendEnabled) {
      _autoSendController.forward(from: 0.0);
    }
  }

  void _cancelInlineEdit() {
    if (!mounted) {
      return;
    }
    FocusScope.of(context).unfocus();
    final String restored = _preEditTranscript.trim().isNotEmpty
        ? _preEditTranscript
        : _transcript;
    setState(() {
      _transcript = restored;
      _reviewController.text = restored;
      _reviewController.selection = TextSelection.collapsed(
        offset: restored.length,
      );
      _isEditingTranscript = false;
      _autoSendLocked = true;
      _statusOverride = 'I heard you say...';
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _reviewFocusNode.removeListener(_onReviewFocusChanged);
    _idleResetTimer?.cancel();
    _autoRelistenTimer?.cancel();
    _autoSendController.removeStatusListener(_onAutoSendAnimationStatus);
    _autoSendController.dispose();
    _reviewFocusNode.dispose();
    _reviewController.dispose();
    _commandController.dispose();
    _pageScrollController.dispose();
    try {
      final VoiceService voice = ref.read(voiceServiceProvider);
      unawaited(voice.cancelListening());
      unawaited(voice.stopSpeaking());
    } catch (_) {}
    super.dispose();
  }

  Future<void> _handleMicTap() async {
    _idleResetTimer?.cancel();
    _autoRelistenTimer?.cancel();
    _stopAutoSendCountdown(lockEditing: true);

    if (_isStartingSpeech) {
      return;
    }

    if (_voiceState == VoiceOrbState.listening) {
      await _pauseSpeech();
      return;
    }

    if (_isListeningPaused) {
      await _resumeSpeaking();
      return;
    }

    if (_voiceState == VoiceOrbState.speaking) {
      await _stopAiSpeaking(
        restartListening: _isPendingApproval || _pendingContactSelection != null,
      );
      return;
    }

    if (_voiceState == VoiceOrbState.processing || _turnInFlight) {
      return;
    }

    HapticFeedback.lightImpact();
    _userStoppedSession = false;
    ref.read(voiceManualStopProvider.notifier).setStopped(false);
    await _beginListening();
  }

  Future<void> _pauseSpeech() async {
    HapticFeedback.lightImpact();
    _stopAutoSendCountdown(lockEditing: true);
    _isListeningPaused = true;
    await ref.read(voiceServiceProvider).stopListening();
    if (!mounted) {
      return;
    }

    final String captured = _reviewController.text.trim().isNotEmpty
        ? _reviewController.text.trim()
        : _transcript.trim();

    if (captured.isEmpty) {
      setState(() {
        _isListeningPaused = true;
        _isReviewingTranscript = false;
        _isEditingTranscript = false;
        _voiceState = VoiceOrbState.paused;
        _statusOverride = 'Take your time.';
      });
      return;
    }

    setState(() {
      _transcript = captured;
      _reviewController.text = captured;
      _reviewController.selection = TextSelection.collapsed(
        offset: captured.length,
      );
      _isListeningPaused = true;
      _isReviewingTranscript = true;
      _isEditingTranscript = false;
      _voiceState = VoiceOrbState.paused;
      _statusOverride = 'Take your time.';
    });
  }

  Future<void> _resumeSpeaking() async {
    HapticFeedback.lightImpact();
    _stopAutoSendCountdown(lockEditing: true);
    _pausedTranscriptPrefix = _reviewController.text.trim();
    _userStoppedSession = false;
    await _beginListening(appendToExisting: true);
  }

  Future<void> _stopAiSpeaking({required bool restartListening}) async {
    HapticFeedback.lightImpact();
    _idleResetTimer?.cancel();
    _autoRelistenTimer?.cancel();
    _speakingCycleId++;
    await ref.read(voiceServiceProvider).stopSpeaking();
    if (!mounted) {
      return;
    }

    if (restartListening) {
      _userStoppedSession = false;
      ref.read(voiceManualStopProvider.notifier).setStopped(false);
      await _beginListening();
      return;
    }

    _userStoppedSession = true;
    ref.read(voiceManualStopProvider.notifier).setStopped(true);
    setState(() {
      _voiceState = VoiceOrbState.idle;
      _statusOverride = 'Ready to listen';
    });
  }

  void _enterTranscriptReview({required bool fromManualPause}) {
    unawaited(ref.read(voiceServiceProvider).stopListening());
    final String captured = _reviewController.text.trim().isNotEmpty
        ? _reviewController.text.trim()
        : _transcript.trim();
    if (captured.isEmpty) {
      setState(() {
        _isListeningPaused = false;
        _isReviewingTranscript = false;
        _isEditingTranscript = false;
        _voiceState = VoiceOrbState.idle;
        _statusOverride = "I couldn't hear you clearly. Please try again.";
      });
      return;
    }

    setState(() {
      _transcript = captured;
      _reviewController.text = captured;
      _reviewController.selection = TextSelection.collapsed(
        offset: captured.length,
      );
      _isReviewingTranscript = true;
      _isEditingTranscript = false;
      _isListeningPaused = fromManualPause;
      _voiceState = VoiceOrbState.completed;
      _statusOverride = 'I heard you say...';
    });

    if (_autoSendEnabled && !fromManualPause && !_autoSendLocked) {
      _autoSendController.forward(from: 0.0);
    }
  }

  Future<void> _confirmAndSendTranscript({
    bool continueHandsFree = false,
  }) async {
    if (_submittedCurrentSpeech || _turnInFlight) {
      return;
    }
    HapticFeedback.lightImpact();
    _stopAutoSendCountdown(lockEditing: false);
    final String corrected = _reviewController.text.trim();
    if (corrected.isEmpty) {
      return;
    }
    FocusScope.of(context).unfocus();
    _submittedCurrentSpeech = true;
    setState(() {
      _isReviewingTranscript = false;
      _isEditingTranscript = false;
      _isListeningPaused = false;
      _pausedTranscriptPrefix = '';
      _autoSendLocked = false;
    });
    await _submitVoiceTurn(corrected, allowContinueLoop: continueHandsFree);
  }

  Future<void> _rerecordTranscript() async {
    HapticFeedback.lightImpact();
    _stopAutoSendCountdown(lockEditing: false);
    FocusScope.of(context).unfocus();
    _pausedTranscriptPrefix = '';
    _reviewController.clear();
    _userStoppedSession = false;
    ref.read(voiceManualStopProvider.notifier).setStopped(false);
    setState(() {
      _transcript = '';
      _isReviewingTranscript = false;
      _isEditingTranscript = false;
      _isListeningPaused = false;
      _autoSendLocked = false;
    });
    await _beginListening();
  }

  void _clearTranscript() {
    HapticFeedback.lightImpact();
    _stopAutoSendCountdown(lockEditing: false);
    if (_isEditingTranscript) {
      _reviewController.clear();
      setState(() {
        _transcript = '';
      });
      return;
    }
    unawaited(ref.read(voiceServiceProvider).cancelListening());
    _pausedTranscriptPrefix = '';
    _reviewController.clear();
    setState(() {
      _transcript = '';
      _isReviewingTranscript = false;
      _isEditingTranscript = false;
      _isListeningPaused = false;
      _autoSendLocked = false;
      _voiceState = VoiceOrbState.idle;
      _statusOverride = 'Ready to listen';
    });
  }

  Future<void> _beginListening({bool appendToExisting = false}) async {
    if (_isStartingSpeech || _turnInFlight) {
      return;
    }
    _isStartingSpeech = true;
    _idleResetTimer?.cancel();
    _autoRelistenTimer?.cancel();
    _stopAutoSendCountdown(lockEditing: appendToExisting);

    final VoiceService voice = ref.read(voiceServiceProvider);
    await voice.stopSpeaking();
    await voice.stopListening();

    try {
      if (!kIsWeb) {
        final MicPermissionResult perm =
            await ref.read(permissionServiceProvider).requestMicrophone();
        if (!mounted) {
          return;
        }
        if (perm == MicPermissionResult.denied ||
            perm == MicPermissionResult.permanentlyDenied) {
          setState(() {
            _micPermissionDenied = true;
            _voiceState = VoiceOrbState.error;
            _statusOverride = 'Microphone permission is needed to use voice.';
            _errorText = null;
          });
          return;
        }
      }

      _micPermissionDenied = false;
      _submittedCurrentSpeech = false;
      final bool keepPendingApproval = _isPendingApproval;
      final String prefix = appendToExisting ? _pausedTranscriptPrefix : '';
      if (!appendToExisting) {
        _pausedTranscriptPrefix = '';
      }

      setState(() {
        _voiceState = VoiceOrbState.listening;
        _isReviewingTranscript = false;
        _isEditingTranscript = false;
        _isListeningPaused = false;
        _autoSendLocked = appendToExisting;
        _transcript = prefix;
        _reviewController.text = prefix;
        _reviewController.selection = TextSelection.collapsed(
          offset: prefix.length,
        );
        _errorText = null;
        _isTunnelError = false;
        _statusOverride = keepPendingApproval
            ? 'Say "Approve" or "Cancel"'
            : "I'm listening...";
        if (!keepPendingApproval && !appendToExisting) {
          _replyText = '';
          _activeAction = null;
          _actionStatusText = null;
          _actionApproved = false;
          _actionRejected = false;
        }
      });

      voice.setShortConfirmationMode(keepPendingApproval);
      final bool started = await voice.startListening(
        locale: _selectedLocale,
        onTranscript: (String words, bool isFinal) {
          if (!mounted ||
              _voiceState != VoiceOrbState.listening ||
              _isListeningPaused) {
            return;
          }
          final String incoming = words.trim();
          final String combined = prefix.isEmpty
              ? words
              : (incoming.isEmpty ? prefix : '$prefix $incoming');

          setState(() {
            _transcript = combined;
            _reviewController.text = combined;
            _reviewController.selection = TextSelection.collapsed(
              offset: combined.length,
            );
          });

          if (!_submittedCurrentSpeech && combined.trim().isNotEmpty) {
            if (_isPendingApproval &&
                (_isApprovalPhrase(combined) ||
                    _isRejectionPhrase(combined))) {
              _submittedCurrentSpeech = true;
              unawaited(
                _submitVoiceTurn(combined.trim(), allowContinueLoop: true),
              );
              return;
            }
            if (isFinal) {
              _enterTranscriptReview(fromManualPause: false);
            }
          }
        },
        onStatus: (String status) {
          if (!mounted) {
            return;
          }
          if ((status == 'done' || status == 'notListening') &&
              _voiceState == VoiceOrbState.listening &&
              !_isListeningPaused &&
              !_isReviewingTranscript &&
              !_submittedCurrentSpeech) {
            if (_transcript.trim().isNotEmpty) {
              _enterTranscriptReview(fromManualPause: false);
            } else {
              setState(() {
                _voiceState = VoiceOrbState.error;
                _errorText = null;
                _statusOverride = "I couldn't hear you clearly. Please try again.";
              });
              _scheduleHandsFreeRelisten(
                delay: const Duration(milliseconds: 900),
              );
            }
          }
        },
        onError: (String message) {
          if (!mounted || _submittedCurrentSpeech || _isListeningPaused) {
            return;
          }
          final String lower = message.toLowerCase();
          if (lower.contains('speech_timeout') || lower.contains('no_match')) {
            if (_transcript.trim().isNotEmpty) {
              _enterTranscriptReview(fromManualPause: true);
            } else {
              setState(() {
                _voiceState = VoiceOrbState.error;
                _errorText = null;
                _statusOverride = "I couldn't hear you clearly. Please try again.";
              });
              _scheduleHandsFreeRelisten(
                delay: const Duration(milliseconds: 900),
              );
            }
            return;
          }
          final bool isPerm = lower.contains('permission');
          if (!isPerm) {
            if (_transcript.trim().isNotEmpty) {
              _enterTranscriptReview(fromManualPause: true);
            } else {
              setState(() {
                _voiceState = VoiceOrbState.error;
                _micPermissionDenied = false;
                _errorText = null;
                _statusOverride = "I couldn't hear you clearly. Please try again.";
              });
              _scheduleHandsFreeRelisten(
                delay: const Duration(milliseconds: 900),
              );
            }
            return;
          }
          setState(() {
            _voiceState = VoiceOrbState.error;
            _micPermissionDenied = true;
            _statusOverride = 'Microphone permission is needed to use voice.';
            _errorText = null;
          });
        },
      );

      if (!started && mounted) {
        setState(() {
          _voiceState = VoiceOrbState.idle;
          _statusOverride = 'Ready to listen';
        });
      }
    } finally {
      _isStartingSpeech = false;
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
        .replaceAll(RegExp(r'[^\p{L}\p{N}\s]', unicode: true), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    return RegExp(
      r'(?:^|\s)(approve|approved|confirm|proceed|yes|ok|okay|pannu|pogu|seri|sari|aama|haan|han|avunu|athe)(?=\s|$)',
    ).hasMatch(lower) ||
        lower.contains('ஆம்') ||
        lower.contains('ஆமா') ||
        lower.contains('சரி') ||
        lower.contains('பண்ணு') ||
        lower.contains('ஓகே') ||
        lower.contains('हाँ') ||
        lower.contains('हां') ||
        lower.contains('ठीक है') ||
        lower.contains('अप्रूव') ||
        lower.contains('అవును') ||
        lower.contains('సరే') ||
        lower.contains('చేయి') ||
        lower.contains('ഓക്കേ') ||
        lower.contains('അതെ') ||
        lower.contains('ശരി') ||
        lower.contains('ചെയ്യൂ') ||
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
        .replaceAll(RegExp(r'[^\p{L}\p{N}\s]', unicode: true), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    return RegExp(
      r'(?:^|\s)(cancel|reject|rejected|abort|venda|vendam|venam|illa|pogakudathu|niruthu|nahi|nahin|vaddu|voddu|vendaam)(?=\s|$)',
    ).hasMatch(lower) ||
        lower.contains('வேண்டாம்') ||
        lower.contains('இல்லை') ||
        lower.contains('நிறுத்து') ||
        lower.contains('ரத்து') ||
        lower.contains('नहीं') ||
        lower.contains('रद्द') ||
        lower.contains('कैंसल') ||
        lower.contains('వద్దు') ||
        lower.contains('రద్దు') ||
        lower.contains('క్యాన్సిల్') ||
        lower.contains('വേണ്ട') ||
        lower.contains('ഇല്ല') ||
        lower.contains('ക്യാൻസൽ') ||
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
        if (allowContinueLoop) {
          _scheduleHandsFreeRelisten(statusText: "I'm listening...");
        }
        return;
      }
    }

    if (_isStopPhrase(prompt)) {
      _userStoppedSession = true;
      ref.read(voiceManualStopProvider.notifier).setStopped(true);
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
    final int requestId = ++_requestSequence;
    _idleResetTimer?.cancel();
    _autoRelistenTimer?.cancel();

    await ref.read(voiceServiceProvider).stopListening();
    if (!mounted || requestId != _requestSequence) {
      return;
    }

    setState(() {
      _transcript = prompt;
      _replyText = '';
      _voiceState = VoiceOrbState.processing;
      _statusOverride = 'Sending your message...';
      _errorText = null;
      _isTunnelError = false;
      _activeAction = null;
      _actionStatusText = null;
      _actionApproved = false;
      _actionRejected = false;
      _guestAuthRequiredPrompt = false;
      _pendingContactSelection = null;
    });

    if (_isGuestSession && _restrictedGuestCommandRegex.hasMatch(prompt)) {
      _turnInFlight = false;
      const String guestNotice =
          'Sign in required: Please sign in or create an account to place calls, access contacts, schedule meetings, or manage personal reminders.';
      setState(() {
        _guestAuthRequiredPrompt = true;
        _replyText = guestNotice;
        _voiceState = VoiceOrbState.speaking;
        _statusOverride = 'Sign in required';
      });
      await ref.read(voiceServiceProvider).playReplyAudio(
            guestNotice,
            languageCode: 'en-IN',
          );
      if (mounted) {
        setState(() {
          _voiceState = VoiceOrbState.idle;
          _statusOverride = 'Ready to listen';
        });
      }
      return;
    }

    if (mounted) {
      setState(() {
        _statusOverride = 'Let me think...';
      });
    }

    final List<Map<String, String>> recentHistory = _history.length > 10
        ? _history.sublist(_history.length - 10)
        : List<Map<String, String>>.from(_history);

    final String requestLang = ChatApiService.resolveRequestLanguage(
      prompt,
      preferred: _activeResponseLang == 'en-IN'
          ? _selectedLocale.apiLanguageCode
          : _activeResponseLang,
    );

    final ChatApiResponse response = await ref
        .read(chatApiServiceProvider)
        .sendAgentTurn(
          prompt,
          history: recentHistory,
          language: requestLang,
          source: 'voice',
        );

    if (!mounted || requestId != _requestSequence) {
      return;
    }
    _turnInFlight = false;

    if (!response.success) {
      final bool isOffline =
          response.message.toLowerCase().contains('cannot connect') ||
          response.message.toLowerCase().contains('timed out');
      final String friendlyError = response.isTunnelError
          ? response.message
          : (isOffline
              ? 'Your internet connection seems unavailable. Please try again.'
              : 'Something went wrong. Please try again.');
      setState(() {
        _voiceState = VoiceOrbState.error;
        _statusOverride = friendlyError;
        _isTunnelError = response.isTunnelError;
        _errorText = response.isTunnelError ? response.message : null;
      });
      return;
    }

    final String? explicitUserLang = ChatApiService.detectLanguageFromText(
      prompt,
    );
    final String? responseScriptLang = ChatApiService.detectLanguageFromText(
      response.message,
    );
    final String? backendLang =
        (response.detectedLang != null &&
            response.detectedLang!.trim().isNotEmpty)
        ? ChatApiService.normalizeLanguageCode(response.detectedLang)
        : null;
    _activeResponseLang =
        explicitUserLang ??
        responseScriptLang ??
        (backendLang != null && backendLang != 'en-IN'
            ? backendLang
            : null) ??
        requestLang;
    ref
        .read(voiceLocaleProvider.notifier)
        .setLocale(NeoVoiceLocale.fromLanguageCode(_activeResponseLang));

    _history.add(<String, String>{'role': 'user', 'content': prompt});
    _history.add(<String, String>{'role': 'assistant', 'content': response.message});

    final AgentActionModel? action = response.action;
    final bool guestBlockedAction = _isGuestSession &&
        action != null &&
        AutomationService.requiresAuthentication(action.name);
    AutomationExecutionResult? execResult;
    final int cycleId = ++_speakingCycleId;

    if (guestBlockedAction) {
      const String guestMsg =
          'Sign in required: Please sign in or create an account to use calls, contacts, meetings, or personal reminders.';
      setState(() {
        _guestAuthRequiredPrompt = true;
        _activeAction = null;
        _replyText = guestMsg;
        _voiceState = VoiceOrbState.speaking;
        _statusOverride = 'Sign in required for personal actions';
      });
      await ref.read(voiceServiceProvider).playReplyAudio(
            guestMsg,
            languageCode: 'en-IN',
          );
      if (mounted && cycleId == _speakingCycleId) {
        setState(() {
          _voiceState = VoiceOrbState.idle;
          _statusOverride = 'Ready to listen';
        });
      }
      return;
    }

    setState(() {
      _replyText = ChatApiService.cleanDisplayReply(response.message);
      _activeAction = action;
      _voiceState = VoiceOrbState.speaking;
      _statusOverride = "Here's what I found.";
    });

    if (action != null && !action.requiresApproval) {
      if (mounted) {
        setState(() {
          _statusOverride = _friendlyActionProgress(action.name);
        });
      }
      execResult = await ref.read(automationServiceProvider).executeAction(
            action,
            isAuthenticated: !_isGuestSession,
          );
      if (mounted) {
        setState(() {
          _actionStatusText = execResult!.message;
          _actionApproved = execResult.executed;
          _guestAuthRequiredPrompt = execResult.requiresAuthentication;
          _statusOverride = "Here's what I found.";
          if (execResult.requiresAuthentication) {
            _activeAction = null;
            _replyText = execResult.message;
          }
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
              languageCode: _activeResponseLang,
            ),
      );
      if (targetRoute == 'open_history') {
        setState(() {
          _voiceState = VoiceOrbState.idle;
          _statusOverride = 'Ready to listen';
        });
        await _openSavedActionsSheet();
        return;
      }
      if (targetRoute.startsWith('toggle_theme')) {
        ref.read(themeModeProvider.notifier).setTheme(
              targetRoute.endsWith('_dark') ? ThemeMode.dark : ThemeMode.light,
            );
      } else if (targetRoute != AppRoutes.voiceOrb) {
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
          languageCode: _activeResponseLang,
        );

    if (!mounted || cycleId != _speakingCycleId) {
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
        _statusOverride = "I'm listening...";
      });
      _scheduleHandsFreeRelisten();
      return;
    }

    setState(() {
      _voiceState = VoiceOrbState.completed;
      _statusOverride = 'Ready to listen';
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

  void _scheduleHandsFreeRelisten({
    Duration delay = const Duration(milliseconds: 450),
    String? statusText,
  }) {
    if (!mounted || !_handsFreeLoop || _userStoppedSession) {
      return;
    }
    if (statusText != null) {
      setState(() {
        _statusOverride = statusText;
      });
    }
    _autoRelistenTimer?.cancel();
    _autoRelistenTimer = Timer(delay, () {
      if (mounted &&
          _handsFreeLoop &&
          !_userStoppedSession &&
          !_turnInFlight &&
          !_isStartingSpeech &&
          !_isReviewingTranscript &&
          !_isListeningPaused) {
        unawaited(_beginListening());
      }
    });
  }

  Future<void> _approveActiveAction() async {
    final AgentActionModel? action = _activeAction;
    if (action == null || _actionRunning) {
      return;
    }
    if (_isGuestSession && AutomationService.requiresAuthentication(action.name)) {
      setState(() {
        _guestAuthRequiredPrompt = true;
        _activeAction = null;
        _replyText =
            'Sign in required: Please sign in or create an account to run calls, contacts, meetings, or personal reminders.';
        _statusOverride = 'Sign in required for personal actions';
      });
      return;
    }
    setState(() => _actionRunning = true);
    final AutomationExecutionResult result = await ref
        .read(automationServiceProvider)
        .executeAction(
          action,
          userApproved: true,
          isAuthenticated: !_isGuestSession,
        );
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
            languageCode: _activeResponseLang,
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
      if (targetRoute.startsWith('toggle_theme')) {
        ref.read(themeModeProvider.notifier).setTheme(
              targetRoute.endsWith('_dark') ? ThemeMode.dark : ThemeMode.light,
            );
      } else if (targetRoute != AppRoutes.voiceOrb) {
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
            languageCode: _activeResponseLang,
          );
    }
    if (mounted &&
        !_userStoppedSession &&
        _pendingContactSelection == null &&
        !_isPendingApproval) {
      _scheduleHandsFreeRelisten(statusText: "I'm listening...");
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
    if (_isGuestSession) {
      await _showGuestSignInSheet(
        featureLabel: 'saved reminders and personal automation history',
      );
      return;
    }
    final List<AgentActionModel> actions =
        await ref.read(chatApiServiceProvider).fetchSavedActions(limit: 20);
    if (!mounted) {
      return;
    }
    final ScrollController sheetScrollController = ScrollController();
    try {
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
                        controller: sheetScrollController,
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
    } finally {
      sheetScrollController.dispose();
    }
  }

  Future<void> _showGuestSignInSheet({
    required String featureLabel,
  }) async {
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (BuildContext sheetContext) {
        final NeoSemanticColors colors = NeoColors.of(sheetContext);
        final TextTheme textTheme = Theme.of(sheetContext).textTheme;
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Icon(
                      Icons.lock_outline_rounded,
                      color: colors.primaryText,
                      size: 22,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Sign in required',
                        style: textTheme.titleMedium,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                  'You are using NEO AI in Guest Mode. Sign in or create an account to access $featureLabel.',
                  style: textTheme.bodyMedium?.copyWith(
                    color: colors.textSecondary,
                  ),
                ),
                const SizedBox(height: 20),
                FilledButton(
                  onPressed: () {
                    Navigator.of(sheetContext).pop();
                    context.push(AppRoutes.login);
                  },
                  child: const Text('Sign In'),
                ),
                const SizedBox(height: 10),
                OutlinedButton(
                  onPressed: () {
                    Navigator.of(sheetContext).pop();
                    context.push(AppRoutes.signup);
                  },
                  child: const Text('Sign Up'),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  String _friendlyActionProgress(String actionName) {
    return switch (actionName.toLowerCase()) {
      'call' || 'dial' => 'Checking your contacts...',
      'meeting' || 'gmeet' => 'Preparing your meeting...',
      'create_reminder' || 'reminder' || 'alarm' => 'Setting up your reminder...',
      'open_chat' || 'chat' || 'navigate_chat' => 'Opening your chat...',
      'navigate' || 'maps' => 'Opening navigation...',
      'search' || 'youtube' => 'Searching for information...',
      _ => 'Working on your request...',
    };
  }

  void _submitTypedCommand() {
    final String text = _commandController.text.trim();
    if (text.isEmpty || _turnInFlight) {
      return;
    }
    FocusScope.of(context).unfocus();
    if (_voiceState == VoiceOrbState.speaking) {
      unawaited(ref.read(voiceServiceProvider).stopSpeaking());
    }
    _stopAutoSendCountdown(lockEditing: false);
    _isReviewingTranscript = false;
    _isListeningPaused = false;
    _pausedTranscriptPrefix = '';
    _commandController.clear();
    _userStoppedSession = false;
    unawaited(_submitVoiceTurn(text, allowContinueLoop: false));
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme colorScheme = Theme.of(context).colorScheme;
    final TextTheme textTheme = Theme.of(context).textTheme;
    final Color accentText = NeoColors.accentTextFor(context);
    final bool alwaysOnEnabled = ref.watch(alwaysOnVoiceProvider);
    final ValueListenable<double> soundLevels =
        ref.read(voiceServiceProvider).soundLevelListenable;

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
              ? math.min(320.0, math.max(240.0, constraints.maxHeight * 0.36))
              : math.min(
                  316.0,
                  math.min(
                    constraints.maxWidth * 0.86,
                    math.max(216.0, constraints.maxHeight * 0.42),
                  ),
                );
          final String liveStatusLabel = _statusOverride ?? _voiceState.statusText;

          final Widget centeredStatusLabel = AnimatedSwitcher(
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
            child: Text(
              liveStatusLabel,
              key: ValueKey<String>(liveStatusLabel),
              textAlign: TextAlign.center,
              style: textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.w500,
                color: _voiceState == VoiceOrbState.error
                    ? colorScheme.error
                    : (_voiceState == VoiceOrbState.idle ||
                            _voiceState == VoiceOrbState.paused)
                        ? colorScheme.onSurfaceVariant
                        : accentText,
              ),
            ),
          );

          final bool showReviewCard = _voiceState == VoiceOrbState.listening ||
              _isReviewingTranscript ||
              (_isListeningPaused &&
                  (_reviewController.text.trim().isNotEmpty ||
                      _transcript.trim().isNotEmpty));

          final Widget? liveControlPills = _voiceState == VoiceOrbState.speaking
              ? Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  alignment: WrapAlignment.center,
                  children: <Widget>[
                    OutlinedButton.icon(
                      key: const ValueKey<String>('voice_stop_tts_button'),
                      onPressed: () =>
                          _stopAiSpeaking(restartListening: false),
                      icon: Icon(
                        Icons.stop_rounded,
                        size: 18,
                        color: colorScheme.onSurface,
                      ),
                      label: const Text('Stop'),
                      style: OutlinedButton.styleFrom(
                        backgroundColor: colorScheme.surface,
                        foregroundColor: colorScheme.onSurface,
                        side: BorderSide(
                          color: colorScheme.outlineVariant
                              .withValues(alpha: 0.7),
                        ),
                        shape: const StadiumBorder(),
                      ),
                    ),
                    FilledButton.icon(
                      key: const ValueKey<String>(
                        'voice_interrupt_tts_button',
                      ),
                      onPressed: () =>
                          _stopAiSpeaking(restartListening: true),
                      icon: const Icon(Icons.mic_rounded, size: 18),
                      label: const Text('Speak Now'),
                      style: FilledButton.styleFrom(
                        backgroundColor: colorScheme.primary,
                        foregroundColor: colorScheme.onPrimary,
                        shape: const StadiumBorder(),
                      ),
                    ),
                  ],
                )
              : (_voiceState == VoiceOrbState.error && !_micPermissionDenied)
                  ? Wrap(
                      spacing: 10,
                      runSpacing: 8,
                      alignment: WrapAlignment.center,
                      children: <Widget>[
                        OutlinedButton.icon(
                          key: const ValueKey<String>('voice_retry_button'),
                          onPressed: _handleMicTap,
                          icon: Icon(
                            Icons.refresh_rounded,
                            size: 18,
                            color: accentText,
                          ),
                          label: Text(
                            'Try again',
                            style: TextStyle(color: accentText),
                          ),
                          style: OutlinedButton.styleFrom(
                            backgroundColor: colorScheme.surface,
                            side: BorderSide(
                              color:
                                  colorScheme.primary.withValues(alpha: 0.55),
                            ),
                            shape: const StadiumBorder(),
                          ),
                        ),
                      ],
                    )
                  : null;

          final Widget? micPermissionBanner = _micPermissionDenied
              ? Container(
                  width: double.infinity,
                  margin: const EdgeInsets.only(top: 10),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: colorScheme.surface,
                    borderRadius: BorderRadius.circular(NeoConstants.radiusLg),
                    border: Border.all(
                      color: NeoColors.warning.withValues(alpha: 0.55),
                    ),
                  ),
                  child: Wrap(
                    spacing: 10,
                    runSpacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: <Widget>[
                      const Icon(
                        Icons.mic_off_rounded,
                        size: 18,
                        color: NeoColors.warning,
                      ),
                      Text(
                        'Microphone permission is needed to use voice.',
                        style: textTheme.bodySmall?.copyWith(
                          color: colorScheme.onSurface,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      OutlinedButton.icon(
                        key: const ValueKey<String>('voice_open_settings_btn'),
                        onPressed: () => unawaited(
                          ref.read(permissionServiceProvider).openSettings(),
                        ),
                        icon: Icon(
                          Icons.settings_rounded,
                          size: 15,
                          color: accentText,
                        ),
                        label: Text(
                          'Open Settings',
                          style: TextStyle(color: accentText),
                        ),
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 6,
                          ),
                          minimumSize: Size.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          side: BorderSide(
                            color: colorScheme.primary.withValues(alpha: 0.6),
                          ),
                          shape: const StadiumBorder(),
                        ),
                      ),
                    ],
                  ),
                )
              : null;

          final Widget centeredHeroStage = Column(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              VoiceOrbStage(
                size: orbStageSize,
                state: _voiceState,
                soundLevelListenable: soundLevels,
                onTapOrb: _handleMicTap,
              ),
              const SizedBox(height: NeoConstants.gutterSm),
              VoiceWaveform(
                state: _voiceState,
                soundLevelListenable: soundLevels,
              ),
              const SizedBox(height: NeoConstants.gutterMd),
              centeredStatusLabel,
              if (liveControlPills != null) ...<Widget>[
                const SizedBox(height: NeoConstants.gutterSm),
                liveControlPills,
              ],
              ?micPermissionBanner,
            ],
          );

          final Widget? transcriptPanel = (showReviewCard ||
                  _transcript.isNotEmpty ||
                  _replyText.isNotEmpty ||
                  _errorText != null ||
                  _pendingContactSelection != null ||
                  _activeAction != null)
              ? Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    if (showReviewCard) ...<Widget>[
                      VoiceTranscriptReviewCard(
                        controller: _reviewController,
                        focusNode: _reviewFocusNode,
                        isListening: _voiceState == VoiceOrbState.listening,
                        isPaused: _isListeningPaused,
                        isReviewing: _isReviewingTranscript,
                        isEditing: _isEditingTranscript,
                        isAutoSendActive: _autoSendController.isAnimating,
                        autoSendAnimation: _autoSendController,
                        hasText: _reviewController.text.trim().isNotEmpty,
                        onStartEditing: _startInlineEdit,
                        onSaveEditing: _saveInlineEdit,
                        onCancelEditing: _cancelInlineEdit,
                        onSend: () => unawaited(_confirmAndSendTranscript()),
                        onResumeSpeaking: () => unawaited(_resumeSpeaking()),
                        onRerecord: () => unawaited(_rerecordTranscript()),
                        onClear: _clearTranscript,
                      ),
                      if (_replyText.isNotEmpty ||
                          _errorText != null ||
                          _pendingContactSelection != null ||
                          _activeAction != null)
                        const SizedBox(height: 10),
                    ],
                    if ((!showReviewCard && _transcript.isNotEmpty) ||
                        _replyText.isNotEmpty ||
                        _errorText != null ||
                        _pendingContactSelection != null ||
                        _activeAction != null)
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: colorScheme.surface,
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(
                            color: colorScheme.outlineVariant
                                .withValues(alpha: 0.55),
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            if (!showReviewCard && _transcript.isNotEmpty)
                              Text(
                                'You: $_transcript',
                                style: textTheme.bodySmall?.copyWith(
                                  color: colorScheme.onSurfaceVariant,
                                ),
                              ),
                            if (_replyText.isNotEmpty) ...<Widget>[
                              if (!showReviewCard && _transcript.isNotEmpty)
                                const SizedBox(height: 6),
                              Text(_replyText, style: textTheme.bodyMedium),
                            ],
                            if (_errorText != null) ...<Widget>[
                              if (!showReviewCard && _transcript.isNotEmpty)
                                const SizedBox(height: 6),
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
                                    final bool ok =
                                        await showUpdateAiTunnelDialog(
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
                            if (_guestAuthRequiredPrompt) ...<Widget>[
                              const SizedBox(height: 12),
                              Wrap(
                                spacing: 10,
                                runSpacing: 8,
                                children: <Widget>[
                                  FilledButton.icon(
                                    onPressed: () =>
                                        context.push(AppRoutes.login),
                                    icon: const Icon(Icons.login_rounded, size: 17),
                                    label: const Text('Sign In'),
                                  ),
                                  OutlinedButton(
                                    onPressed: () =>
                                        context.push(AppRoutes.signup),
                                    child: const Text('Sign Up'),
                                  ),
                                ],
                              ),
                            ],
                            if (_pendingContactSelection != null)
                              ContactDisambiguationCard(
                                selection: _pendingContactSelection!,
                                onSelectContact: (NeoContactCandidate c) =>
                                    unawaited(_selectVoiceContactCandidate(c)),
                                onCancel: () => unawaited(
                                  _cancelVoiceContactSelection(
                                    spokenFeedback: false,
                                  ),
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
                                needsAccessibilitySetup:
                                    _needsAccessibilitySetup,
                                onApprove: _approveActiveAction,
                                onReject: _rejectActiveAction,
                                onOpenAccessibilitySettings: () => unawaited(
                                  ref
                                      .read(phoneAutomationServiceProvider)
                                      .openAccessibilitySettings(),
                                ),
                                onOpenAgain: () => unawaited(
                                  ref
                                      .read(automationServiceProvider)
                                      .executeAction(
                                        _activeAction!,
                                        userApproved: true,
                                      ),
                                ),
                              ),
                          ],
                        ),
                      ),
                  ],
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
                          key: _voiceState == VoiceOrbState.listening
                              ? const ValueKey<String>('voice_pause_button')
                              : null,
                          onTap: _voiceState == VoiceOrbState.processing
                              ? null
                              : _handleMicTap,
                          customBorder: const CircleBorder(),
                          child: Tooltip(
                            message: _voiceState == VoiceOrbState.listening
                                ? 'Pause listening'
                                : _voiceState == VoiceOrbState.speaking
                                    ? 'Stop speaking'
                                    : _voiceState == VoiceOrbState.processing
                                        ? 'Processing...'
                                        : _isListeningPaused
                                            ? 'Resume speaking'
                                            : _voiceState == VoiceOrbState.error
                                                ? 'Retry listening'
                                                : 'Start voice assistant',
                            child: SizedBox(
                              width: 64,
                              height: 64,
                              child: _voiceState == VoiceOrbState.processing
                                  ? Center(
                                      child: SizedBox(
                                        width: 24,
                                        height: 24,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2.5,
                                          color: colorScheme.onPrimary,
                                        ),
                                      ),
                                    )
                                  : AnimatedSwitcher(
                                      duration: const Duration(milliseconds: 180),
                                      child: Icon(
                                        _voiceState == VoiceOrbState.listening
                                            ? Icons.pause_rounded
                                            : _voiceState == VoiceOrbState.speaking
                                                ? Icons.stop_rounded
                                                : _voiceState == VoiceOrbState.error
                                                    ? Icons.refresh_rounded
                                                    : Icons.mic_rounded,
                                        key: ValueKey<VoiceOrbState>(_voiceState),
                                        size: 28,
                                        color: colorScheme.onPrimary,
                                      ),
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
                      icon: alwaysOnEnabled
                          ? Icons.sensors_rounded
                          : Icons.sensors_off_rounded,
                      tooltip: alwaysOnEnabled
                          ? 'Always-On background voice: ON'
                          : 'Always-On background voice: OFF',
                      iconColor: alwaysOnEnabled
                          ? accentText
                          : colorScheme.onSurfaceVariant,
                      onPressed: () => unawaited(_toggleAlwaysOnMode()),
                    ),
                    SizedBox(
                      width: constraints.maxWidth < 260
                          ? NeoConstants.gutterSm
                          : NeoConstants.gutterMd,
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

          final StartupSessionState startupState = ref.watch(startupStateProvider);
          final bool isAuthenticated =
              ref.watch(authSessionProvider).isAuthenticated;
          final bool showGuestHeader =
              !isAuthenticated && startupState.isGuestMode;
          final Widget voiceHeader = NeoBackHeader(
            fallbackRoute: AppRoutes.welcome,
            trailing: showGuestHeader
                ? NeoHeaderChipButton(
                    label: 'Guest',
                    leadingIcon: Icons.person_outline_rounded,
                    onPressed: () => context.push(AppRoutes.login),
                  )
                : null,
          );

          return SingleChildScrollView(
            controller: _pageScrollController,
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: constraints.maxHeight),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: <Widget>[
                  voiceHeader,
                  Center(
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        maxWidth: isLaptop ? 640 : double.infinity,
                      ),
                      child: Padding(
                        padding: EdgeInsets.symmetric(
                          horizontal: isLaptop ? 24 : 0,
                          vertical: NeoConstants.gutterSm,
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: <Widget>[
                            centeredHeroStage,
                            if (transcriptPanel != null) ...<Widget>[
                              const SizedBox(height: NeoConstants.gutterMd),
                              transcriptPanel,
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                  Center(
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        maxWidth: isLaptop ? 560 : double.infinity,
                      ),
                      child: bottomControlsDock,
                    ),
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
