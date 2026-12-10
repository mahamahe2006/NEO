import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'http_transport_response.dart';

/// Native (`dart:io`) HTTP GET adapter for Android and desktop targets.
Future<HttpTransportResponse> performHttpGet(
  Uri uri,
  Duration timeout,
) async {
  final HttpClient client = HttpClient()..connectionTimeout = timeout;

  try {
    final HttpClientRequest request = await client.getUrl(uri).timeout(timeout);
    request.headers.set(HttpHeaders.acceptHeader, 'application/json');

    final HttpClientResponse response = await request.close().timeout(timeout);
    final String body = await response
        .transform(utf8.decoder)
        .join()
        .timeout(timeout);

    return HttpTransportResponse(
      statusCode: response.statusCode,
      body: body,
    );
  } on SocketException catch (error) {
    throw Exception('Network unreachable: ${error.message}');
  } on HttpException catch (error) {
    throw Exception('HTTP error: ${error.message}');
  } finally {
    client.close(force: true);
  }
}

/// Native (`dart:io`) HTTP POST JSON adapter for Android and desktop targets.
Future<HttpTransportResponse> performHttpPost(
  Uri uri,
  String jsonBody,
  Duration timeout,
) async {
  final HttpClient client = HttpClient()
    ..connectionTimeout = const Duration(seconds: 10);

  try {
    final HttpClientRequest request = await client.postUrl(uri).timeout(timeout);
    request.headers.set(HttpHeaders.contentTypeHeader, 'application/json; charset=utf-8');
    request.headers.set(HttpHeaders.acceptHeader, 'application/json');
    request.add(utf8.encode(jsonBody));

    final HttpClientResponse response = await request.close().timeout(timeout);
    final String body = await response
        .transform(utf8.decoder)
        .join()
        .timeout(timeout);

    return HttpTransportResponse(
      statusCode: response.statusCode,
      body: body,
    );
  } on SocketException catch (error) {
    throw Exception('Network unreachable: ${error.message}');
  } on HttpException catch (error) {
    throw Exception('HTTP error: ${error.message}');
  } finally {
    client.close(force: true);
  }
}
