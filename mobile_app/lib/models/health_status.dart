/// Overall health state returned by the PHP backend `/api/health` endpoint.
enum BackendHealthState {
  unknown,
  checking,
  healthy,
  degraded,
  error,
}

/// Immutable result of a backend health probe.
class HealthCheckResult {
  const HealthCheckResult({
    required this.state,
    required this.serverStatus,
    required this.databaseStatus,
    required this.message,
    this.statusCode,
    this.checkedAt,
  });

  const HealthCheckResult.initial()
    : state = BackendHealthState.unknown,
      serverStatus = 'not checked',
      databaseStatus = 'not checked',
      message = 'Tap Refresh to check backend and database connectivity.',
      statusCode = null,
      checkedAt = null;

  final BackendHealthState state;
  final String serverStatus;
  final String databaseStatus;
  final String message;
  final int? statusCode;
  final DateTime? checkedAt;

  bool get isHealthy => state == BackendHealthState.healthy;
  bool get isServerReachable =>
      state == BackendHealthState.healthy ||
      state == BackendHealthState.degraded;

  String get shortLabel {
    switch (state) {
      case BackendHealthState.unknown:
        return 'Not Checked';
      case BackendHealthState.checking:
        return 'Checking...';
      case BackendHealthState.healthy:
        return 'Connected';
      case BackendHealthState.degraded:
        return 'DB Offline';
      case BackendHealthState.error:
        return 'Not Connected';
    }
  }
}
