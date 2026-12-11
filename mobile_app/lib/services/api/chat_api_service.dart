import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'api_config.dart';
import 'dio_client.dart';

/// Result of calling the PHP `/api/chat` endpoint.
class ChatApiResponse {
  const ChatApiResponse({
    required this.success,
    required this.message,
    this.source,
  });

  final bool success;
  final String message;
  final String? source;
}

/// Communicates with the existing PHP backend chat endpoint without fabricating replies.
class ChatApiService {
  ChatApiService(this._dioClient);

  final DioClient _dioClient;

  Future<ChatApiResponse> sendMessage(
    String text, {
    List<Map<String, String>> history = const <Map<String, String>>[],
  }) async {
    try {
      final Response<dynamic> response = await _dioClient.client.post<dynamic>(
        ApiConfig.chatPath,
        data: <String, dynamic>{
          'message': text,
          'history': history,
          'language': 'English (US)',
        },
        options: Options(receiveTimeout: ApiConfig.chatTimeout),
      );

      final dynamic body = response.data;
      if (response.statusCode == 200 &&
          body is Map<String, dynamic> &&
          body['reply'] is String) {
        return ChatApiResponse(
          success: true,
          message: body['reply'] as String,
          source: body['source'] as String?,
        );
      }

      return const ChatApiResponse(
        success: false,
        message: 'Unexpected response from PHP backend.',
      );
    } on DioException catch (error) {
      final dynamic data = error.response?.data;
      if (data is Map<String, dynamic> && data['error'] is String) {
        return ChatApiResponse(
          success: false,
          message: data['error'] as String,
        );
      }
      return ChatApiResponse(
        success: false,
        message:
            'Unable to reach PHP backend at ${ApiConfig.baseUrl}. Start the PHP server to receive live responses.',
      );
    } catch (_) {
      return const ChatApiResponse(
        success: false,
        message: 'Failed to connect to the backend service.',
      );
    }
  }
}

final chatApiServiceProvider = Provider<ChatApiService>(
  (Ref ref) => ChatApiService(ref.watch(dioClientProvider)),
);
