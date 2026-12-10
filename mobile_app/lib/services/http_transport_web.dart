import 'dart:async';
// ignore: avoid_web_libraries_in_flutter, deprecated_member_use
import 'dart:html' as html;

import 'http_transport_response.dart';

Future<HttpTransportResponse> _sendRequest({
  required String method,
  required Uri uri,
  required Duration timeout,
  String? jsonBody,
}) {
  final Completer<HttpTransportResponse> completer =
      Completer<HttpTransportResponse>();
  final html.HttpRequest request = html.HttpRequest()
    ..open(method, uri.toString(), async: true)
    ..timeout = timeout.inMilliseconds
    ..setRequestHeader('Accept', 'application/json');

  if (jsonBody != null) {
    request.setRequestHeader('Content-Type', 'application/json');
  }

  request.onLoad.listen((_) {
    if (!completer.isCompleted) {
      completer.complete(
        HttpTransportResponse(
          statusCode: request.status ?? 0,
          body: request.responseText ?? '',
        ),
      );
    }
  });

  request.onTimeout.listen((_) {
    if (!completer.isCompleted) {
      completer.completeError(
        TimeoutException('Browser HTTP request timed out', timeout),
      );
    }
  });

  request.onError.listen((_) {
    if (!completer.isCompleted) {
      completer.completeError(
        Exception('Could not reach backend at $uri from browser.'),
      );
    }
  });

  if (jsonBody != null) {
    request.send(jsonBody);
  } else {
    request.send();
  }
  return completer.future;
}

/// Browser (`XMLHttpRequest`) HTTP GET adapter for Flutter Web / Chrome.
Future<HttpTransportResponse> performHttpGet(
  Uri uri,
  Duration timeout,
) {
  return _sendRequest(method: 'GET', uri: uri, timeout: timeout);
}

/// Browser (`XMLHttpRequest`) HTTP POST JSON adapter for Flutter Web / Chrome.
Future<HttpTransportResponse> performHttpPost(
  Uri uri,
  String jsonBody,
  Duration timeout,
) {
  return _sendRequest(
    method: 'POST',
    uri: uri,
    timeout: timeout,
    jsonBody: jsonBody,
  );
}
