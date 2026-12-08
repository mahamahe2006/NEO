import '../core/config/api_config.dart';

/// Represents current backend and AI engine connectivity status.
enum BackendConnectionState {
  notConnected,
}

/// Reports honest connectivity state for Phase 1 UI without making network calls yet.
class ConnectionStatusService {
  const ConnectionStatusService();

  BackendConnectionState get currentState => BackendConnectionState.notConnected;

  String get shortLabel => 'Not Connected';

  String get detailMessage =>
      'Backend API (${ApiConfig.baseUrl}) and AI model integration are not connected yet.';
}
