/// Backend API configuration for NEO AI.
///
/// Defaults to the Android Emulator loopback address (`http://10.0.2.2:5000`).
/// Override at build/run time using:
/// `flutter run --dart-define=NEO_API_BASE_URL=http://<YOUR_LAN_IP>:5000`
class ApiConfig {
  ApiConfig._();

  static const String _defaultEmulatorUrl = 'http://10.0.2.2:5000';

  static const String baseUrl = String.fromEnvironment(
    'NEO_API_BASE_URL',
    defaultValue: _defaultEmulatorUrl,
  );

  static const String healthPath = '/api/health';

  static const Duration requestTimeout = Duration(seconds: 10);

  static Uri get healthUri => Uri.parse('$baseUrl$healthPath');
}
