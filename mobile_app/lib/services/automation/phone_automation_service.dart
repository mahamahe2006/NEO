import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Outcome of an Android cross-app Accessibility automation invocation.
class PhoneAutomationResult {
  const PhoneAutomationResult({
    required this.success,
    required this.message,
    this.needsAccessibility = false,
  });

  final bool success;
  final String message;
  final bool needsAccessibility;
}

/// Bridges Flutter to Android's `NeoAccessibilityService` via `neo.ai/phone_automation`.
class PhoneAutomationService {
  static const MethodChannel _channel = MethodChannel('neo.ai/phone_automation');

  static const Map<String, String> _knownPackages = <String, String>{
    'calendar': 'com.google.android.calendar',
    'google calendar': 'com.google.android.calendar',
    'notes': 'com.google.android.keep',
    'keep': 'com.google.android.keep',
    'google keep': 'com.google.android.keep',
    'gmail': 'com.google.android.gm',
    'whatsapp': 'com.whatsapp',
    'youtube': 'com.google.android.youtube',
    'maps': 'com.google.android.apps.maps',
    'google maps': 'com.google.android.apps.maps',
    'chrome': 'com.android.chrome',
  };

  bool get isSupportedPlatform =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  String resolveAndroidPackage(
    String targetApp, {
    String? explicitPackage,
  }) {
    final String explicit = (explicitPackage ?? '').trim();
    if (explicit.isNotEmpty) {
      return explicit;
    }
    final String key = targetApp.trim().toLowerCase();
    return _knownPackages[key] ?? '';
  }

  List<Map<String, dynamic>> buildFallbackSteps({
    required String targetApp,
    required String packageName,
    required Map<String, dynamic> fields,
  }) {
    final String app = targetApp.trim().toLowerCase();
    final String title = (fields['title'] ?? '').toString().trim();
    final String notes = (fields['notes'] ?? '').toString().trim();

    if (app.contains('keep') || app.contains('note')) {
      return <Map<String, dynamic>>[
        <String, dynamic>{'action': 'OPEN_APP', 'package_name': packageName},
        <String, dynamic>{'action': 'CLICK_TEXT', 'target': 'Take a note'},
        if (title.isNotEmpty)
          <String, dynamic>{
            'action': 'INPUT_TEXT',
            'label': 'Title',
            'value': title,
          },
        if (notes.isNotEmpty)
          <String, dynamic>{
            'action': 'INPUT_TEXT',
            'label': 'Note',
            'value': notes,
          },
      ];
    }

    return <Map<String, dynamic>>[
      <String, dynamic>{'action': 'OPEN_APP', 'package_name': packageName},
      <String, dynamic>{'action': 'CLICK_TEXT', 'target': 'Create'},
      <String, dynamic>{'action': 'CLICK_TEXT', 'target': 'Event'},
      if (title.isNotEmpty)
        <String, dynamic>{
          'action': 'INPUT_TEXT',
          'label': 'Add title',
          'value': title,
        },
    ];
  }

  Future<bool> isAccessibilityEnabled() async {
    if (!isSupportedPlatform) {
      return false;
    }
    try {
      final bool? enabled =
          await _channel.invokeMethod<bool>('isAccessibilityEnabled');
      return enabled == true;
    } catch (_) {
      return false;
    }
  }

  Future<bool> openAccessibilitySettings() async {
    if (!isSupportedPlatform) {
      return false;
    }
    try {
      final bool? opened =
          await _channel.invokeMethod<bool>('openAccessibilitySettings');
      return opened == true;
    } catch (_) {
      return false;
    }
  }

  Future<PhoneAutomationResult> openApp({
    required String appName,
    String? packageName,
  }) async {
    if (!isSupportedPlatform) {
      return const PhoneAutomationResult(
        success: false,
        message: 'Opening phone apps runs on Android devices.',
      );
    }

    try {
      final dynamic raw = await _channel.invokeMethod<dynamic>(
        'openApp',
        <String, dynamic>{
          'appName': appName.trim(),
          'packageName': (packageName ?? '').trim(),
        },
      );
      if (raw is Map) {
        return PhoneAutomationResult(
          success: raw['success'] == true,
          message: (raw['message'] ?? 'Opened $appName.').toString(),
        );
      }
      return PhoneAutomationResult(
        success: false,
        message: 'Unable to launch $appName on this phone.',
      );
    } catch (_) {
      return PhoneAutomationResult(
        success: false,
        message: 'Unable to launch $appName on this phone.',
      );
    }
  }

  Future<bool> openCalendarEvent({
    required String title,
    String description = '',
    int? beginTimeMs,
    int? endTimeMs,
  }) async {
    if (!isSupportedPlatform) {
      return false;
    }
    try {
      final bool? opened = await _channel.invokeMethod<bool>(
        'openCalendarEvent',
        <String, dynamic>{
          'title': title,
          'description': description,
          'beginTime': ?beginTimeMs,
          'endTime': ?endTimeMs,
        },
      );
      return opened == true;
    } catch (_) {
      return false;
    }
  }

  Future<PhoneAutomationResult> runAutomation({
    required String packageName,
    String appName = '',
    required List<Map<String, dynamic>> steps,
  }) async {
    if (!isSupportedPlatform) {
      return const PhoneAutomationResult(
        success: false,
        message: 'Cross-app phone automation requires an Android device.',
      );
    }

    try {
      final dynamic raw = await _channel.invokeMethod<dynamic>(
        'runAutomation',
        <String, dynamic>{
          'packageName': packageName,
          'appName': appName,
          'steps': steps,
        },
      );
      if (raw is Map) {
        return PhoneAutomationResult(
          success: raw['success'] == true,
          needsAccessibility: raw['needsAccessibility'] == true,
          message: (raw['message'] ?? 'Automation finished.').toString(),
        );
      }
      return const PhoneAutomationResult(
        success: false,
        message: 'Unexpected result from Android automation service.',
      );
    } on PlatformException catch (error) {
      return PhoneAutomationResult(
        success: false,
        message: error.message ?? 'Android automation failed.',
      );
    } catch (_) {
      return const PhoneAutomationResult(
        success: false,
        message: 'Android automation service unavailable.',
      );
    }
  }

  Future<bool> playAudioBase64(String audioBase64) async {
    if (!isSupportedPlatform || audioBase64.trim().isEmpty) {
      return false;
    }
    try {
      final bool? played = await _channel.invokeMethod<bool>(
        'playAudioBase64',
        <String, dynamic>{'audioBase64': audioBase64},
      );
      return played == true;
    } catch (_) {
      return false;
    }
  }

  Future<bool> canDrawOverlays() async {
    if (!isSupportedPlatform) {
      return false;
    }
    try {
      final bool? allowed = await _channel.invokeMethod<bool>('canDrawOverlays');
      return allowed == true;
    } catch (_) {
      return false;
    }
  }

  Future<bool> openOverlaySettings() async {
    if (!isSupportedPlatform) {
      return false;
    }
    try {
      final bool? opened =
          await _channel.invokeMethod<bool>('openOverlaySettings');
      return opened == true;
    } catch (_) {
      return false;
    }
  }

  Future<bool> startBackgroundVoiceService({
    required String baseUrl,
    String? authToken,
    String language = 'en-IN',
  }) async {
    if (!isSupportedPlatform) {
      return false;
    }
    try {
      final bool? started = await _channel.invokeMethod<bool>(
        'startBackgroundVoiceService',
        <String, dynamic>{
          'baseUrl': baseUrl.trim(),
          'authToken': (authToken ?? '').trim(),
          'language': language.trim(),
        },
      );
      return started == true;
    } catch (_) {
      return false;
    }
  }

  Future<bool> stopBackgroundVoiceService() async {
    if (!isSupportedPlatform) {
      return false;
    }
    try {
      final bool? stopped =
          await _channel.invokeMethod<bool>('stopBackgroundVoiceService');
      return stopped == true;
    } catch (_) {
      return false;
    }
  }

  Future<bool> isBackgroundVoiceRunning() async {
    if (!isSupportedPlatform) {
      return false;
    }
    try {
      final bool? running =
          await _channel.invokeMethod<bool>('isBackgroundVoiceRunning');
      return running == true;
    } catch (_) {
      return false;
    }
  }
}

final phoneAutomationServiceProvider = Provider<PhoneAutomationService>(
  (Ref ref) => PhoneAutomationService(),
);
