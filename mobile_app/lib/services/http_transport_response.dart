/// Minimal HTTP response payload returned by platform transport adapters.
class HttpTransportResponse {
  const HttpTransportResponse({
    required this.statusCode,
    required this.body,
  });

  final int statusCode;
  final String body;
}
