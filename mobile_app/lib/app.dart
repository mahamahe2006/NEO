import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/constants/neo_constants.dart';
import 'core/routes/app_routes.dart';
import 'core/theme/neo_theme.dart';
import 'core/theme/theme_provider.dart';
import 'services/api/api_config.dart';
import 'services/api/permission_service.dart';
import 'services/authentication/auth_service.dart';
import 'services/automation/phone_automation_service.dart';
import 'services/voice/voice_service.dart';

/// Root NEO AI application configured light-first with GoRouter and global
/// Always-On background voice handover across all screens and external apps.
class NeoAiApp extends ConsumerStatefulWidget {
  const NeoAiApp({super.key});

  @override
  ConsumerState<NeoAiApp> createState() => _NeoAiAppState();
}

class _NeoAiAppState extends ConsumerState<NeoAiApp>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      return;
    }
    if (state == AppLifecycleState.paused) {
      unawaited(_startBackgroundVoiceOnLeave());
    } else if (state == AppLifecycleState.resumed) {
      unawaited(_stopBackgroundVoiceOnReturn());
    }
  }

  Future<void> _startBackgroundVoiceOnLeave() async {
    try {
      if (!ref.read(alwaysOnVoiceProvider) ||
          ref.read(voiceManualStopProvider)) {
        return;
      }
      final VoiceService voice = ref.read(voiceServiceProvider);
      unawaited(voice.stopListening());
      unawaited(voice.stopSpeaking());

      final bool micGranted = await ref
          .read(permissionServiceProvider)
          .hasMicrophonePermission();
      if (!micGranted || !mounted) {
        return;
      }

      final String rawBaseUrl = ApiConfig.baseUrl;
      final String effectiveBaseUrl = rawBaseUrl.contains('10.0.2.2')
          ? ApiConfig.androidCandidates.first
          : rawBaseUrl;
      await ref.read(phoneAutomationServiceProvider).startBackgroundVoiceService(
            baseUrl: effectiveBaseUrl,
            authToken: ref.read(authSessionProvider).token,
            language: ref.read(voiceLocaleProvider).apiLanguageCode,
          );
    } catch (_) {}
  }

  Future<void> _stopBackgroundVoiceOnReturn() async {
    try {
      final PhoneAutomationService phoneAuto = ref.read(
        phoneAutomationServiceProvider,
      );
      if (await phoneAuto.isBackgroundVoiceRunning()) {
        await phoneAuto.stopBackgroundVoiceService();
      }
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final router = ref.watch(appRouterProvider);
    final ThemeMode themeMode = ref.watch(themeModeProvider);

    return MaterialApp.router(
      title: NeoConstants.appName,
      debugShowCheckedModeBanner: false,
      theme: NeoTheme.lightTheme,
      darkTheme: NeoTheme.darkTheme,
      themeMode: themeMode,
      routerConfig: router,
    );
  }
}
