import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:speech_to_text/speech_recognition_error.dart';
import 'package:speech_to_text/speech_recognition_result.dart';
import 'package:speech_to_text/speech_to_text.dart';

/// Supported Siri/Alexa speech input locales.
enum NeoVoiceLocale {
  auto('Auto', ''),
  english('English', 'en_IN'),
  tamil('தமிழ்', 'ta_IN');

  const NeoVoiceLocale(this.label, this.sttLocaleId);
  final String label;
  final String sttLocaleId;
}

/// Cross-platform Speech-to-Text + Text-to-Speech coordinator for Android & Chrome Web.
class VoiceService {
  VoiceService() {
    _configureTts();
  }

  final SpeechToText _speech = SpeechToText();
  final FlutterTts _tts = FlutterTts();

  bool _speechReady = false;
  bool _ttsConfigured = false;
  bool _isSpeaking = false;

  bool get isListening => _speech.isListening;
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
    await stopSpeaking();

    try {
      if (!_speechReady) {
        _speechReady = await _speech.initialize(
          onStatus: (String status) => onStatus?.call(status),
          onError: (SpeechRecognitionError err) =>
              onError?.call(err.errorMsg),
        );
      }

      if (!_speechReady) {
        onError?.call('Speech recognition is unavailable on this browser or device.');
        return false;
      }

      await _speech.listen(
        onResult: (SpeechRecognitionResult result) {
          onTranscript(result.recognizedWords, result.finalResult);
        },
        listenOptions: SpeechListenOptions(
          listenMode: ListenMode.confirmation,
          partialResults: true,
          cancelOnError: true,
          pauseFor: const Duration(seconds: 3),
          listenFor: const Duration(seconds: 30),
          localeId: locale.sttLocaleId.isEmpty ? null : locale.sttLocaleId,
        ),
      );
      return true;
    } catch (_) {
      onError?.call('Unable to start microphone listening.');
      return false;
    }
  }

  Future<void> stopListening() async {
    try {
      if (_speech.isListening) {
        await _speech.stop();
      }
    } catch (_) {}
  }

  Future<void> cancelListening() async {
    try {
      if (_speech.isListening) {
        await _speech.cancel();
      }
    } catch (_) {}
  }

  Future<void> speak(
    String text, {
    String languageCode = 'en-IN',
  }) async {
    final String cleanText = text.trim();
    if (cleanText.isEmpty) {
      return;
    }

    await _configureTts();
    _isSpeaking = true;
    try {
      final String resolvedLang = _resolveTtsLanguage(cleanText, languageCode);
      try {
        await _tts.setLanguage(resolvedLang);
      } catch (_) {}
      await _tts.speak(cleanText);
    } catch (_) {
      // Do not crash UI if TTS engine rejects playback in headless/muted environments.
    } finally {
      _isSpeaking = false;
    }
  }

  Future<void> stopSpeaking() async {
    _isSpeaking = false;
    try {
      await _tts.stop();
    } catch (_) {}
  }

  String _resolveTtsLanguage(String text, String requestedLang) {
    final bool hasTamilScript = RegExp(r'[\u0B80-\u0BFF]').hasMatch(text);
    if (hasTamilScript || requestedLang.toLowerCase().startsWith('ta')) {
      return 'ta-IN';
    }
    if (requestedLang.toLowerCase().startsWith('en')) {
      return 'en-IN';
    }
    return 'en-US';
  }

  void dispose() {
    unawaited(cancelListening());
    unawaited(stopSpeaking());
  }
}

final voiceServiceProvider = Provider<VoiceService>((Ref ref) {
  final VoiceService service = VoiceService();
  ref.onDispose(service.dispose);
  return service;
});
