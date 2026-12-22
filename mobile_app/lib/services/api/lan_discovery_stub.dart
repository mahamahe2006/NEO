/// Web/stub implementation where browser URL (`localhost` or `--dart-define`)
/// directly determines the backend endpoint.
Future<List<String>> discoverLocalLanPortCandidates({int port = 5000}) async =>
    const <String>[];
