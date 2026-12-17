import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:permission_handler/permission_handler.dart';

import '../neo_permission_manager.dart';

/// Runtime microphone permission status for the Voice Orb assistant.
enum MicPermissionResult {
  granted,
  denied,
  permanentlyDenied,
  unavailable,
}

/// Checks and requests microphone permission just-in-time via [NeoPermissionManager].
class PermissionService {
  const PermissionService([NeoPermissionManager? manager]) : _manager = manager;

  final NeoPermissionManager? _manager;

  Future<MicPermissionResult> requestMicrophone() async {
    if (kIsWeb) {
      return MicPermissionResult.unavailable;
    }
    final NeoPermissionManager manager = _manager ?? NeoPermissionManager();
    final NeoPermissionCheckResult result = await manager.ensurePermission(
      Permission.microphone,
      featureLabel: 'Microphone',
    );
    if (result.granted) {
      return MicPermissionResult.granted;
    }
    if (result.permanentlyDenied) {
      return MicPermissionResult.permanentlyDenied;
    }
    if (defaultTargetPlatform != TargetPlatform.android &&
        defaultTargetPlatform != TargetPlatform.iOS) {
      return MicPermissionResult.unavailable;
    }
    return MicPermissionResult.denied;
  }

  /// Non-prompting check whether microphone permission is already granted.
  Future<bool> hasMicrophonePermission() async {
    if (kIsWeb) {
      return false;
    }
    try {
      return await Permission.microphone.isGranted;
    } catch (_) {
      return false;
    }
  }

  /// Opens OS app settings so users can enable denied/permanently denied mic access.
  Future<bool> openSettings() async {
    if (_manager != null) {
      return _manager.openAppPermissionSettings();
    }
    try {
      return await openAppSettings();
    } catch (_) {
      return false;
    }
  }
}

final permissionServiceProvider = Provider<PermissionService>(
  (Ref ref) => PermissionService(ref.watch(neoPermissionManagerProvider)),
);
