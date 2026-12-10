import 'http_transport_response.dart';

Future<HttpTransportResponse> performHttpGet(
  Uri uri,
  Duration timeout,
) {
  throw UnsupportedError('HTTP GET is not supported on this platform.');
}

Future<HttpTransportResponse> performHttpPost(
  Uri uri,
  String jsonBody,
  Duration timeout,
) {
  throw UnsupportedError('HTTP POST is not supported on this platform.');
}
