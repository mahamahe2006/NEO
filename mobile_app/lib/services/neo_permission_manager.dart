import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:permission_handler/permission_handler.dart';

/// Callback signature for requesting a batch of permissions.
typedef PermissionBatchRequester = Future<Map<Permission, PermissionStatus>> Function(
  List<Permission> permissions,
);

/// Callback signature for reading a single permission's current status.
typedef PermissionStatusReader = Future<PermissionStatus> Function(
  Permission permission,
);

/// Callback signature for requesting a single permission.
typedef SinglePermissionRequester = Future<PermissionStatus> Function(
  Permission permission,
);

/// Callback signature for opening OS app permission settings.
typedef AppSettingsOpener = Future<bool> Function();

/// Aggregated runtime status summary returned by [NeoPermissionManager].
class NeoPermissionSummary {
  const NeoPermissionSummary({
    required this.statuses,
    required this.isSupportedPlatform,
  });

  factory NeoPermissionSummary.unavailable() {
    return const NeoPermissionSummary(
      statuses: <Permission, PermissionStatus>{},
      isSupportedPlatform: false,
    );
  }

  final Map<Permission, PermissionStatus> statuses;
  final bool isSupportedPlatform;

  PermissionStatus statusOf(Permission permission) =>
      statuses[permission] ?? PermissionStatus.denied;

  static bool _isAllowedStatus(PermissionStatus status) =>
      status.isGranted || status.isLimited || status.isProvisional;

  bool get microphoneGranted =>
      _isAllowedStatus(statusOf(Permission.microphone));

  bool get contactsGranted =>
      _isAllowedStatus(statusOf(Permission.contacts));

  bool get calendarGranted =>
      _isAllowedStatus(statusOf(Permission.calendarFullAccess));

  bool get notificationsGranted =>
      _isAllowedStatus(statusOf(Permission.notification));

  bool get phoneCallGranted => _isAllowedStatus(statusOf(Permission.phone));

  bool get allCoreGranted =>
      microphoneGranted &&
      contactsGranted &&
      calendarGranted &&
      notificationsGranted;

  List<Permission> get deniedPermissions => statuses.entries
      .where(
        (MapEntry<Permission, PermissionStatus> entry) =>
            !_isAllowedStatus(entry.value),
      )
      .map((MapEntry<Permission, PermissionStatus> entry) => entry.key)
      .toList();

  List<Permission> get permanentlyDeniedPermissions => statuses.entries
      .where(
        (MapEntry<Permission, PermissionStatus> entry) =>
            entry.value.isPermanentlyDenied,
      )
      .map((MapEntry<Permission, PermissionStatus> entry) => entry.key)
      .toList();

  bool get hasAnyPermanentlyDenied => permanentlyDeniedPermissions.isNotEmpty;

  String get summaryMessage {
    if (!isSupportedPlatform) {
      return 'Runtime Android permissions are only prompted on Android devices.';
    }
    if (allCoreGranted) {
      return 'All core NEO permissions granted (Mic, Contacts, Calendar, Notifications).';
    }
    final List<String> missing = <String>[
      if (!microphoneGranted) 'Microphone',
      if (!contactsGranted) 'Contacts',
      if (!calendarGranted) 'Calendar',
      if (!notificationsGranted) 'Notifications',
    ];
    return 'Missing permissions: ${missing.join(', ')}. Features needing them will fall back safely.';
  }
}

/// Safe single-permission check/request result that distinguishes Denied vs Permanently Denied.
class NeoPermissionCheckResult {
  const NeoPermissionCheckResult({
    required this.granted,
    required this.permanentlyDenied,
    required this.status,
    required this.message,
  });

  final bool granted;
  final bool permanentlyDenied;
  final PermissionStatus status;
  final String message;
}

/// Unified runtime permission manager for NEO AI on Android.
/// Requests Microphone, Contacts, Calendar, Notifications, and Phone together cleanly
/// and catches platform/plugin exceptions so Denied or Permanently Denied states never crash.
class NeoPermissionManager {
  NeoPermissionManager({
    PermissionBatchRequester? requestBatch,
    PermissionStatusReader? readStatus,
    SinglePermissionRequester? requestSingle,
    AppSettingsOpener? openSettings,
    this.overrideSupportedPlatform,
  })  : _requestBatch = requestBatch ?? _defaultBatchRequester,
        _readStatus = readStatus ?? _defaultStatusReader,
        _requestSingle = requestSingle ?? _defaultSingleRequester,
        _openSettings = openSettings ?? openAppSettings;

  final PermissionBatchRequester _requestBatch;
  final PermissionStatusReader _readStatus;
  final SinglePermissionRequester _requestSingle;
  final AppSettingsOpener _openSettings;
  final bool? overrideSupportedPlatform;

  static const List<Permission> startupPermissions = <Permission>[
    Permission.microphone,
    Permission.contacts,
    Permission.calendarFullAccess,
    Permission.notification,
    Permission.phone,
  ];

  bool _startupPromptAttempted = false;
  Future<NeoPermissionSummary>? _inFlightBatch;
  NeoPermissionSummary? _lastSummary;

  bool get hasAttemptedStartupPrompt => _startupPromptAttempted;
  NeoPermissionSummary? get lastSummary => _lastSummary;

  bool get _isAndroidRuntime {
    if (overrideSupportedPlatform != null) {
      return overrideSupportedPlatform!;
    }
    return !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
  }

  static Future<Map<Permission, PermissionStatus>> _defaultBatchRequester(
    List<Permission> permissions,
  ) =>
      permissions.request();

  static Future<PermissionStatus> _defaultStatusReader(Permission permission) =>
      permission.status;

  static Future<PermissionStatus> _defaultSingleRequester(
    Permission permission,
  ) =>
      permission.request();

  /// Triggers [requestAllNeoPermissions] at most once per app launch after Splash.
  Future<NeoPermissionSummary> ensureStartupPermissionsRequested() async {
    if (_startupPromptAttempted && _lastSummary != null) {
      return _lastSummary!;
    }
    _startupPromptAttempted = true;
    return requestAllNeoPermissions();
  }

  /// Requests Microphone, Contacts, Calendar, Notifications, and Phone permissions
  /// together cleanly in one unified prompt flow and returns a [NeoPermissionSummary].
  Future<NeoPermissionSummary> requestAllNeoPermissions() async {
    _startupPromptAttempted = true;
    if (!_isAndroidRuntime) {
      final NeoPermissionSummary unavailable =
          NeoPermissionSummary.unavailable();
      _lastSummary = unavailable;
      return unavailable;
    }

    if (_inFlightBatch != null) {
      return _inFlightBatch!;
    }

    final Future<NeoPermissionSummary> batchFuture = _executeBatchRequest();
    _inFlightBatch = batchFuture;
    try {
      final NeoPermissionSummary summary = await batchFuture;
      _lastSummary = summary;
      return summary;
    } finally {
      _inFlightBatch = null;
    }
  }

  Future<NeoPermissionSummary> _executeBatchRequest() async {
    try {
      final Map<Permission, PermissionStatus> raw = await _requestBatch(
        startupPermissions,
      );
      return NeoPermissionSummary(
        statuses: Map<Permission, PermissionStatus>.unmodifiable(raw),
        isSupportedPlatform: true,
      );
    } on MissingPluginException {
      return NeoPermissionSummary.unavailable();
    } on PlatformException {
      return NeoPermissionSummary.unavailable();
    } catch (_) {
      return NeoPermissionSummary.unavailable();
    }
  }

  /// Reads the current [PermissionStatus] safely without throwing.
  Future<PermissionStatus> getStatus(Permission permission) async {
    if (!_isAndroidRuntime) {
      return PermissionStatus.denied;
    }
    try {
      return await _readStatus(permission);
    } on MissingPluginException {
      return PermissionStatus.denied;
    } catch (_) {
      return PermissionStatus.denied;
    }
  }

  /// Returns true when [permission] is currently granted/limited/provisional.
  Future<bool> isGranted(Permission permission) async {
    final PermissionStatus status = await getStatus(permission);
    return status.isGranted || status.isLimited || status.isProvisional;
  }

  /// Returns true when [permission] was permanently denied ("Don't ask again").
  Future<bool> isPermanentlyDenied(Permission permission) async {
    final PermissionStatus status = await getStatus(permission);
    return status.isPermanentlyDenied;
  }

  /// Ensures a single runtime permission is available, returning a safe structured
  /// outcome without throwing if the user previously Denied or Permanently Denied it.
  Future<NeoPermissionCheckResult> ensurePermission(
    Permission permission, {
    required String featureLabel,
  }) async {
    if (!_isAndroidRuntime) {
      return NeoPermissionCheckResult(
        granted: false,
        permanentlyDenied: false,
        status: PermissionStatus.denied,
        message:
            '$featureLabel permission checks run on Android devices only.',
      );
    }

    try {
      PermissionStatus status = await _readStatus(permission);
      if (status.isGranted || status.isLimited || status.isProvisional) {
        return NeoPermissionCheckResult(
          granted: true,
          permanentlyDenied: false,
          status: status,
          message: '$featureLabel permission is granted.',
        );
      }

      if (status.isPermanentlyDenied) {
        return NeoPermissionCheckResult(
          granted: false,
          permanentlyDenied: true,
          status: status,
          message:
              '$featureLabel permission is permanently denied. Enable it in Android Settings -> Apps -> NEO AI -> Permissions.',
        );
      }

      status = await _requestSingle(permission);
      if (status.isGranted || status.isLimited || status.isProvisional) {
        return NeoPermissionCheckResult(
          granted: true,
          permanentlyDenied: false,
          status: status,
          message: '$featureLabel permission granted.',
        );
      }

      if (status.isPermanentlyDenied) {
        return NeoPermissionCheckResult(
          granted: false,
          permanentlyDenied: true,
          status: status,
          message:
              '$featureLabel permission is permanently denied. Enable it in Android App Settings to use this action.',
        );
      }

      return NeoPermissionCheckResult(
        granted: false,
        permanentlyDenied: false,
        status: status,
        message:
            '$featureLabel permission was denied. Allow access when prompted or in Settings.',
      );
    } on MissingPluginException {
      return NeoPermissionCheckResult(
        granted: false,
        permanentlyDenied: false,
        status: PermissionStatus.denied,
        message: '$featureLabel permission plugin is unavailable on this runtime.',
      );
    } catch (_) {
      return NeoPermissionCheckResult(
        granted: false,
        permanentlyDenied: false,
        status: PermissionStatus.denied,
        message: 'Could not verify $featureLabel permission right now.',
      );
    }
  }

  /// Safely opens Android App Settings so users can re-enable permanently denied permissions.
  Future<bool> openAppPermissionSettings() async {
    if (!_isAndroidRuntime) {
      return false;
    }
    try {
      return await _openSettings();
    } catch (_) {
      return false;
    }
  }
}

final neoPermissionManagerProvider = Provider<NeoPermissionManager>(
  (Ref ref) => NeoPermissionManager(),
);
