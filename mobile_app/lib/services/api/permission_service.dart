import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:permission_handler/permission_handler.dart';

/// Runtime microphone permission status for the Voice Orb assistant.
enum MicPermissionResult {
  granted,
  denied,
  permanentlyDenied,
  unavailable,
}

/// Checks and requests microphone permission just-in-time via permission_handler.
class PermissionService {
  const PermissionService();

  Future<MicPermissionResult> requestMicrophone() async {
    if (kIsWeb) {
      return MicPermissionResult.unavailable;
    }
    try {
      final PermissionStatus status = await Permission.microphone.request();
      if (status.isGranted || status.isLimited) {
        return MicPermissionResult.granted;
      }
      if (status.isPermanentlyDenied) {
        return MicPermissionResult.permanentlyDenied;
      }
      return MicPermissionResult.denied;
    } catch (_) {
      return MicPermissionResult.unavailable;
    }
  }
}

final permissionServiceProvider = Provider<PermissionService>(
  (Ref ref) => const PermissionService(),
);
