import 'package:flutter/foundation.dart';
import 'package:permission_handler/permission_handler.dart';

/// Standardized permission state exposed to NEO UI screens.
enum NeoPermissionState {
  unknown,
  granted,
  denied,
  permanentlyDenied,
  unavailableOnPlatform,
}

/// Just-in-time runtime permission wrapper using permission_handler.
class PermissionService {
  const PermissionService();

  Future<NeoPermissionState> checkMicrophone() =>
      _checkPermission(Permission.microphone);

  Future<NeoPermissionState> requestMicrophone() =>
      _requestPermission(Permission.microphone);

  Future<NeoPermissionState> checkContacts() =>
      _checkPermission(Permission.contacts);

  Future<NeoPermissionState> requestContacts() =>
      _requestPermission(Permission.contacts);

  Future<NeoPermissionState> checkLocation() =>
      _checkPermission(Permission.locationWhenInUse);

  Future<NeoPermissionState> requestLocation() =>
      _requestPermission(Permission.locationWhenInUse);

  Future<NeoPermissionState> checkNotifications() =>
      _checkPermission(Permission.notification);

  Future<NeoPermissionState> requestNotifications() =>
      _requestPermission(Permission.notification);

  Future<NeoPermissionState> _checkPermission(Permission permission) async {
    if (kIsWeb) {
      return NeoPermissionState.unavailableOnPlatform;
    }
    try {
      final PermissionStatus status = await permission.status;
      return _mapStatus(status);
    } catch (_) {
      return NeoPermissionState.unavailableOnPlatform;
    }
  }

  Future<NeoPermissionState> _requestPermission(Permission permission) async {
    if (kIsWeb) {
      return NeoPermissionState.unavailableOnPlatform;
    }
    try {
      final PermissionStatus status = await permission.request();
      return _mapStatus(status);
    } catch (_) {
      return NeoPermissionState.unavailableOnPlatform;
    }
  }

  NeoPermissionState _mapStatus(PermissionStatus status) {
    if (status.isGranted || status.isLimited) {
      return NeoPermissionState.granted;
    }
    if (status.isPermanentlyDenied) {
      return NeoPermissionState.permanentlyDenied;
    }
    return NeoPermissionState.denied;
  }
}
