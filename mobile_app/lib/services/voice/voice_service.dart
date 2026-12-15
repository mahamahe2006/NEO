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
  auto('Auto', '', ''),
  english('English', 'en_IN', 'en-IN'),
  tamil('தமிழ்', 'ta_IN', 'ta-IN');

  const NeoVoiceLocale(this.label, this.androidLocaleId, this.webLocaleId);
  final String label;
  final String androidLocaleId;
  final String webLocaleId;

  String? get platformLocaleId {
    final String raw = kIsWeb ? webLocaleId : androidLocaleId;
    return raw.isEmpty ? null : raw;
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

  bool _speechReady = false;
  bool _ttsConfigured = false;
  bool _isStartingSpeech = false;
  bool _isSpeaking = false;
  int _speechSessionId = 0;
  int _ttsSessionId = 0;
  Timer? _webSilenceTimer;
  String _lastTranscript = '';
  void Function(String status)? _activeOnStatus;
  void Function(String error)? _activeOnError;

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
        await Future<void>.delayed(const Duration(milliseconds: 120));
      }

      if (sessionId != _speechSessionId) {
        return false;
      }

      _lastTranscript = '';
      _webSilenceTimer?.cancel();

      await _speech.listen(
        onResult: (SpeechRecognitionResult result) {
          if (sessionId != _speechSessionId) {
            return;
          }
          _lastTranscript = result.recognizedWords;
          _webSilenceTimer?.cancel();
          onTranscript(result.recognizedWords, result.finalResult);

          // Chrome Web SpeechRecognition reports partial results even after a phrase ends;
          // emit a final transcript automatically after 1.7s of silence.
          if (kIsWeb &&
              !result.finalResult &&
              result.recognizedWords.trim().isNotEmpty) {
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
          listenMode: ListenMode.confirmation,
          partialResults: true,
          cancelOnError: true,
          pauseFor: const Duration(seconds: 6),
          listenFor: const Duration(seconds: 60),
          localeId: locale.platformLocaleId,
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

  Future<void> stopListening() async {
    _webSilenceTimer?.cancel();
    try {
      if (_speech.isListening) {
        await _speech.stop();
      }
    } catch (_) {}
  }

  Future<void> cancelListening() async {
    _speechSessionId++;
    _webSilenceTimer?.cancel();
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
    unawaited(cancelListening());
    unawaited(stopSpeaking());
  }
}

final voiceServiceProvider = Provider<VoiceService>((Ref ref) {
  final VoiceService service =
      VoiceService(ref.watch(phoneAutomationServiceProvider));
  ref.onDispose(service.dispose);
  return service;
});
