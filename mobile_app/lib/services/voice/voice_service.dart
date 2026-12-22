import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:speech_to_text/speech_recognition_error.dart';
import 'package:speech_to_text/speech_recognition_result.dart';
import 'package:speech_to_text/speech_to_text.dart';

import '../automation/phone_automation_service.dart';

/// Supported Siri/Alexa speech input locales.
enum NeoVoiceLocale {
  auto('Auto', '', '', 'en-IN'),
  english('English', 'en_IN', 'en-IN', 'en-IN'),
  tamil('தமிழ்', 'ta_IN', 'ta-IN', 'ta-IN'),
  hindi('हिन्दी', 'hi_IN', 'hi-IN', 'hi-IN'),
  telugu('తెలుగు', 'te_IN', 'te-IN', 'te-IN'),
  malayalam('മലയാളം', 'ml_IN', 'ml-IN', 'ml-IN');

  const NeoVoiceLocale(
    this.label,
    this.androidLocaleId,
    this.webLocaleId,
    this.apiLanguageCode,
  );

  final String label;
  final String androidLocaleId;
  final String webLocaleId;
  final String apiLanguageCode;

  String? get platformLocaleId {
    final String raw = kIsWeb ? webLocaleId : androidLocaleId;
    return raw.isEmpty ? null : raw;
  }

  static NeoVoiceLocale fromLanguageCode(String? code) {
    final String clean = (code ?? '').trim().toLowerCase();
    if (clean.startsWith('ta')) return NeoVoiceLocale.tamil;
    if (clean.startsWith('hi')) return NeoVoiceLocale.hindi;
    if (clean.startsWith('te')) return NeoVoiceLocale.telugu;
    if (clean.startsWith('ml')) return NeoVoiceLocale.malayalam;
    return NeoVoiceLocale.auto;
  }
}

/// Cross-platform Speech-to-Text + Text-to-Speech coordinator for Android & Chrome Web.
class VoiceService {
  VoiceService(this._phoneAutomation) {
    _configureTts();
  }

  final PhoneAutomationService _phoneAutomation;

  final SpeechToText _speech = SpeechToText();
  final FlutterTts _tts = FlutterTts();
  final ValueNotifier<double> _soundLevelNotifier = ValueNotifier<double>(0.0);

  bool _speechReady = false;
  bool _ttsConfigured = false;
  bool _isStartingSpeech = false;
  bool _isSpeaking = false;
  int _speechSessionId = 0;
  int _ttsSessionId = 0;
  Timer? _webSilenceTimer;
  Timer? _levelDecayTimer;
  Timer? _ttsPulseTimer;
  String _lastTranscript = '';
  void Function(String status)? _activeOnStatus;
  void Function(String error)? _activeOnError;
  List<LocaleName> _deviceLocales = const <LocaleName>[];
  bool _shortConfirmationMode = false;

  /// Smooth normalized live audio amplitude (`0.0` at silence to `1.0` at peak)
  /// driven strictly by actual microphone input or active TTS playback.
  ValueListenable<double> get soundLevelListenable => _soundLevelNotifier;

  void _pushSmoothedLevel(double target) {
    final double clamped = target.clamp(0.0, 1.0);
    final double prev = _soundLevelNotifier.value;
    final double alpha = clamped > prev ? 0.38 : 0.18;
    final double next = prev + ((clamped - prev) * alpha);
    _soundLevelNotifier.value = next < 0.015 ? 0.0 : next.clamp(0.0, 1.0);
  }

  void _resetAudioLevel() {
    _levelDecayTimer?.cancel();
    _ttsPulseTimer?.cancel();
    _soundLevelNotifier.value = 0.0;
  }

  void setShortConfirmationMode(bool enabled) {
    _shortConfirmationMode = enabled;
  }

  bool get isListening => _speech.isListening;
  bool get isStartingSpeech => _isStartingSpeech;
  bool get isSpeaking => _isSpeaking;

  Future<void> _configureTts() async {
    if (_ttsConfigured) {
      return;
    }
    _ttsConfigured = true;
    try {
      await _tts.awaitSpeakCompletion(true);
      await _tts.setSpeechRate(kIsWeb ? 1.0 : 0.5);
      await _tts.setVolume(1.0);
      await _tts.setPitch(1.0);
      _tts.setCompletionHandler(() {
        _isSpeaking = false;
      });
      _tts.setCancelHandler(() {
        _isSpeaking = false;
      });
    } catch (_) {
      // Some web/desktop contexts delay TTS initialization until user gesture.
    }
  }

  Future<bool> startListening({
    required NeoVoiceLocale locale,
    required void Function(String text, bool isFinal) onTranscript,
    void Function(String status)? onStatus,
    void Function(String error)? onError,
  }) async {
    if (_isStartingSpeech) {
      return false;
    }
    if (_isSpeaking) {
      await stopSpeaking();
      await Future<void>.delayed(const Duration(milliseconds: 160));
    }
    _isStartingSpeech = true;
    final int sessionId = ++_speechSessionId;
    _activeOnStatus = onStatus;
    _activeOnError = onError;

    try {
      // Always stop any active speech or TTS before starting a new session so
      // mic input and speaker output never collide or echo.
      await stopSpeaking();
      await stopListening();

      if (!_speechReady) {
        _speechReady = await _speech.initialize(
          onStatus: (String status) => _activeOnStatus?.call(status),
          onError: (SpeechRecognitionError err) =>
              _activeOnError?.call(err.errorMsg),
        );
        if (_speechReady) {
          try {
            _deviceLocales = await _speech.locales();
          } catch (_) {
            _deviceLocales = const <LocaleName>[];
          }
        }
      }

      if (sessionId != _speechSessionId) {
        return false;
      }

      if (!_speechReady) {
        _activeOnError?.call(
          kIsWeb
              ? 'Speech recognition requires Chrome/Edge with microphone permission allowed.'
              : 'Speech recognition is unavailable on this device.',
        );
        return false;
      }

      if (_speech.isListening) {
        await _speech.cancel();
        await Future<void>.delayed(const Duration(milliseconds: 140));
      }

      if (sessionId != _speechSessionId) {
        return false;
      }

      _lastTranscript = '';
      _webSilenceTimer?.cancel();
      final String? resolvedLocaleId = _resolveSupportedLocaleId(locale);

      final bool shortConfirmation = _shortConfirmationMode;
      _shortConfirmationMode = false;

      await _speech.listen(
        onSoundLevelChange: (double level) {
          if (sessionId != _speechSessionId || !_speech.isListening) {
            return;
          }
          // speech_to_text reports roughly -2..10 dB on mobile microphones.
          final double normalized = ((level + 2.0) / 12.0).clamp(0.0, 1.0);
          _pushSmoothedLevel(normalized);
          _levelDecayTimer?.cancel();
          _levelDecayTimer = Timer(const Duration(milliseconds: 220), () {
            if (sessionId == _speechSessionId) {
              _pushSmoothedLevel(0.0);
            }
          });
        },
        onResult: (SpeechRecognitionResult result) {
          if (sessionId != _speechSessionId) {
            return;
          }
          final String incoming = result.recognizedWords.trim();
          final String effective = incoming.isNotEmpty
              ? result.recognizedWords
              : (result.finalResult ? _lastTranscript : '');
          if (incoming.isNotEmpty) {
            _lastTranscript = result.recognizedWords;
            if (kIsWeb) {
              _pushSmoothedLevel(result.finalResult ? 0.25 : 0.65);
              _levelDecayTimer?.cancel();
              _levelDecayTimer = Timer(const Duration(milliseconds: 240), () {
                if (sessionId == _speechSessionId) {
                  _pushSmoothedLevel(0.0);
                }
              });
            }
          }
          _webSilenceTimer?.cancel();
          if (effective.trim().isNotEmpty || !result.finalResult) {
            onTranscript(effective, result.finalResult);
          }

          // Chrome Web SpeechRecognition reports partial results even after a phrase ends;
          // emit a final transcript automatically after 1.7s of silence.
          if (kIsWeb &&
              !result.finalResult &&
              _lastTranscript.trim().isNotEmpty) {
            _webSilenceTimer = Timer(const Duration(milliseconds: 1700), () {
              if (sessionId != _speechSessionId) {
                return;
              }
              final String pending = _lastTranscript.trim();
              if (pending.isNotEmpty) {
                unawaited(stopListening());
                onTranscript(pending, true);
              }
            });
          }
        },
        listenOptions: SpeechListenOptions(
          listenMode: shortConfirmation
              ? ListenMode.confirmation
              : ListenMode.dictation,
          partialResults: true,
          cancelOnError: false,
          pauseFor: Duration(seconds: shortConfirmation ? 3 : 6),
          listenFor: const Duration(seconds: 60),
          localeId: resolvedLocaleId,
        ),
      );
      return true;
    } on MissingPluginException {
      _activeOnError?.call(
        'Voice plugin not loaded in running session. Stop Flutter (q) and re-run flutter run.',
      );
      return false;
    } catch (error) {
      _activeOnError?.call('Unable to start microphone listening ($error).');
      return false;
    } finally {
      _isStartingSpeech = false;
    }
  }

  String? _resolveSupportedLocaleId(NeoVoiceLocale locale) {
    final String? desired = locale.platformLocaleId;
    if (desired == null || _deviceLocales.isEmpty) {
      return desired;
    }

    String norm(String id) => id.replaceAll('-', '_').toLowerCase();
    final String desiredNorm = norm(desired);
    for (final LocaleName entry in _deviceLocales) {
      if (norm(entry.localeId) == desiredNorm) {
        return entry.localeId;
      }
    }

    final String langPrefix = desiredNorm.split('_').first;
    for (final LocaleName entry in _deviceLocales) {
      final String candidate = norm(entry.localeId);
      if (candidate == langPrefix || candidate.startsWith('${langPrefix}_')) {
        return entry.localeId;
      }
    }
    return null;
  }

  Future<void> stopListening() async {
    _webSilenceTimer?.cancel();
    _resetAudioLevel();
    try {
      if (_speech.isListening) {
        await _speech.stop();
      }
    } catch (_) {}
  }

  Future<void> cancelListening() async {
    _speechSessionId++;
    _webSilenceTimer?.cancel();
    _resetAudioLevel();
    _activeOnStatus = null;
    _activeOnError = null;
    try {
      if (_speech.isListening) {
        await _speech.cancel();
      }
    } catch (_) {}
  }

  Future<void> playReplyAudio(
    String text, {
    String? audioBase64,
    String languageCode = 'en-IN',
  }) async {
    final int sessionId = ++_ttsSessionId;
    if (audioBase64 != null && audioBase64.trim().isNotEmpty) {
      _isSpeaking = true;
      try {
        final bool played = await _phoneAutomation.playAudioBase64(audioBase64);
        if (played || sessionId != _ttsSessionId) {
          return;
        }
      } finally {
        if (sessionId == _ttsSessionId) {
          _isSpeaking = false;
        }
      }
    }
    if (sessionId != _ttsSessionId) {
      return;
    }
    await _speakWithSession(text, languageCode: languageCode, sessionId: sessionId);
  }

  Future<void> speak(
    String text, {
    String languageCode = 'en-IN',
  }) async {
    final int sessionId = ++_ttsSessionId;
    await _speakWithSession(text, languageCode: languageCode, sessionId: sessionId);
  }

  Future<void> _speakWithSession(
    String text, {
    required String languageCode,
    required int sessionId,
  }) async {
    final String cleanText = text.trim();
    if (cleanText.isEmpty || sessionId != _ttsSessionId) {
      return;
    }

    await _configureTts();
    if (sessionId != _ttsSessionId) {
      return;
    }

    final List<String> chunks = _splitTtsChunks(cleanText);
    _isSpeaking = true;
    int pulseStep = 0;
    _ttsPulseTimer?.cancel();
    _ttsPulseTimer = Timer.periodic(const Duration(milliseconds: 90), (_) {
      if (!_isSpeaking || sessionId != _ttsSessionId) {
        return;
      }
      pulseStep++;
      final double envelope = 0.32 + (0.36 * ((pulseStep % 4) / 3.0));
      _pushSmoothedLevel(envelope);
    });
    try {
      final String resolvedLang = _resolveTtsLanguage(cleanText, languageCode);
      try {
        await _tts.setLanguage(resolvedLang);
      } catch (_) {}

      for (final String chunk in chunks) {
        if (sessionId != _ttsSessionId) {
          break;
        }
        await _tts
            .speak(chunk)
            .timeout(const Duration(seconds: 15), onTimeout: () {});
      }
    } catch (_) {
      // Do not crash UI if TTS engine rejects playback in headless/muted environments.
    } finally {
      if (sessionId == _ttsSessionId) {
        _isSpeaking = false;
        _resetAudioLevel();
      }
    }
  }

  List<String> _splitTtsChunks(String text, {int maxChunkChars = 240}) {
    if (text.length <= maxChunkChars) {
      return <String>[text];
    }
    final List<String> sentences = text.split(RegExp(r'(?<=[.!?।])\s+'));
    final List<String> chunks = <String>[];
    final StringBuffer current = StringBuffer();

    for (final String sentence in sentences) {
      final String trimmed = sentence.trim();
      if (trimmed.isEmpty) {
        continue;
      }
      if (current.isNotEmpty && current.length + trimmed.length + 1 > maxChunkChars) {
        chunks.add(current.toString().trim());
        current.clear();
      }
      if (current.isNotEmpty) {
        current.write(' ');
      }
      current.write(trimmed);
    }
    if (current.isNotEmpty) {
      chunks.add(current.toString().trim());
    }
    return chunks.isEmpty ? <String>[text] : chunks;
  }

  Future<void> stopSpeaking() async {
    _ttsSessionId++;
    _isSpeaking = false;
    _resetAudioLevel();
    try {
      await _tts.stop();
    } catch (_) {}
  }

  String _resolveTtsLanguage(String text, String requestedLang) {
    if (RegExp(r'[\u0B80-\u0BFF]').hasMatch(text)) {
      return 'ta-IN';
    }
    if (RegExp(r'[\u0D00-\u0D7F]').hasMatch(text)) {
      return 'ml-IN';
    }
    if (RegExp(r'[\u0C00-\u0C7F]').hasMatch(text)) {
      return 'te-IN';
    }
    if (RegExp(r'[\u0900-\u097F]').hasMatch(text)) {
      return 'hi-IN';
    }
    final String lower = requestedLang.toLowerCase();
    if (lower.startsWith('ta')) return 'ta-IN';
    if (lower.startsWith('ml')) return 'ml-IN';
    if (lower.startsWith('te')) return 'te-IN';
    if (lower.startsWith('hi')) return 'hi-IN';
    return 'en-IN';
  }

  void dispose() {
    _webSilenceTimer?.cancel();
    _resetAudioLevel();
    _soundLevelNotifier.dispose();
    unawaited(cancelListening());
    unawaited(stopSpeaking());
  }
}

class VoiceLocaleNotifier extends Notifier<NeoVoiceLocale> {
  @override
  NeoVoiceLocale build() => NeoVoiceLocale.auto;

  void setLocale(NeoVoiceLocale locale) {
    state = locale;
  }
}

final voiceLocaleProvider =
    NotifierProvider<VoiceLocaleNotifier, NeoVoiceLocale>(
      VoiceLocaleNotifier.new,
    );

class AlwaysOnVoiceNotifier extends Notifier<bool> {
  @override
  bool build() => false;

  void setEnabled(bool enabled) {
    state = enabled;
  }

  void toggle() {
    state = !state;
  }
}

final alwaysOnVoiceProvider =
    NotifierProvider<AlwaysOnVoiceNotifier, bool>(
      AlwaysOnVoiceNotifier.new,
    );

class VoiceManualStopNotifier extends Notifier<bool> {
  @override
  bool build() => false;

  void setStopped(bool stopped) {
    state = stopped;
  }
}

final voiceManualStopProvider =
    NotifierProvider<VoiceManualStopNotifier, bool>(
      VoiceManualStopNotifier.new,
    );

final voiceServiceProvider = Provider<VoiceService>((Ref ref) {
  final VoiceService service =
      VoiceService(ref.watch(phoneAutomationServiceProvider));
  ref.onDispose(service.dispose);
  return service;
});
