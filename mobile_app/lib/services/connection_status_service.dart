import '../core/config/api_config.dart';
import '../models/health_status.dart';

/// Summarizes current backend and AI engine connectivity for UI indicators.
class ConnectionStatusService {
  const ConnectionStatusService();

  String shortLabelFor(HealthCheckResult result) => result.shortLabel;

  String detailMessageFor(HealthCheckResult result, String baseUrl) {
    switch (result.state) {
      case BackendHealthState.healthy:
        return 'PHP backend ($baseUrl) and MySQL are connected. AI chat engine will integrate in Phase 2.';
      case BackendHealthState.degraded:
        return 'PHP server ($baseUrl) is reachable, but MySQL is disconnected: ${result.message}';
      case BackendHealthState.checking:
        return 'Checking PHP backend health at $baseUrl...';
      case BackendHealthState.unknown:
      case BackendHealthState.error:
        return 'Backend API (${ApiConfig.normalizeBaseUrl(baseUrl)}) is not connected: ${result.message}';
    }
  }
}
