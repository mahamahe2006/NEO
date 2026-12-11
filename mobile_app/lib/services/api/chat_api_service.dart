import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/chat/models/chat_models.dart';
import 'api_config.dart';
import 'dio_client.dart';

/// Result of calling the PHP `/api/chat` endpoint.
class ChatApiResponse {
  const ChatApiResponse({
    required this.success,
    required this.message,
    this.source,
    this.conversation,
  });

  final bool success;
  final String message;
  final String? source;
  final ChatConversation? conversation;
}

/// Communicates with the PHP backend chat & conversation history endpoints.
class ChatApiService {
  ChatApiService(this._dioClient);

  final DioClient _dioClient;

  Future<ChatApiResponse> sendMessage(
    String text, {
    int? conversationId,
    List<Map<String, String>> history = const <Map<String, String>>[],
  }) async {
    try {
      final Map<String, dynamic> payload = <String, dynamic>{
        'message': text,
        'history': history,
        'language': 'English (US)',
      };
      if (conversationId != null && conversationId > 0) {
        payload['conversation_id'] = conversationId;
      }

      final Response<dynamic> response = await _dioClient.client.post<dynamic>(
        ApiConfig.chatPath,
        data: payload,
        options: Options(receiveTimeout: ApiConfig.chatTimeout),
      );

      final dynamic body = response.data;
      if (response.statusCode == 200 &&
          body is Map<String, dynamic> &&
          body['reply'] is String) {
        final dynamic rawConvo = body['conversation'];
        return ChatApiResponse(
          success: true,
          message: body['reply'] as String,
          source: body['source'] as String?,
          conversation: rawConvo is Map<String, dynamic>
              ? ChatConversation.fromJson(rawConvo)
              : null,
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

  Future<List<ChatConversation>> listConversations() async {
    final Response<dynamic> response =
        await _dioClient.client.get<dynamic>(ApiConfig.conversationsPath);
    final dynamic body = response.data;
    if (response.statusCode == 200 &&
        body is Map<String, dynamic> &&
        body['conversations'] is List<dynamic>) {
      return (body['conversations'] as List<dynamic>)
          .whereType<Map<String, dynamic>>()
          .map(ChatConversation.fromJson)
          .toList();
    }
    return const <ChatConversation>[];
  }

  Future<({ChatConversation conversation, List<ChatMessage> messages})?>
      getConversation(int id) async {
    final Response<dynamic> response = await _dioClient.client
        .get<dynamic>('${ApiConfig.conversationsPath}/$id');
    final dynamic body = response.data;
    if (response.statusCode == 200 &&
        body is Map<String, dynamic> &&
        body['conversation'] is Map<String, dynamic>) {
      final ChatConversation convo = ChatConversation.fromJson(
        body['conversation'] as Map<String, dynamic>,
      );
      final List<dynamic> rawMsgs =
          (body['messages'] as List<dynamic>?) ?? const <dynamic>[];
      final List<ChatMessage> messages = rawMsgs
          .whereType<Map<String, dynamic>>()
          .map(ChatMessage.fromJson)
          .toList();
      return (conversation: convo.copyWith(messages: messages), messages: messages);
    }
    return null;
  }

  Future<ChatConversation?> renameConversation(int id, String title) async {
    final Response<dynamic> response = await _dioClient.client.patch<dynamic>(
      '${ApiConfig.conversationsPath}/$id',
      data: <String, dynamic>{'title': title},
    );
    final dynamic body = response.data;
    if (response.statusCode == 200 &&
        body is Map<String, dynamic> &&
        body['conversation'] is Map<String, dynamic>) {
      return ChatConversation.fromJson(
        body['conversation'] as Map<String, dynamic>,
      );
    }
    return null;
  }

  Future<bool> deleteConversation(int id) async {
    final Response<dynamic> response = await _dioClient.client
        .delete<dynamic>('${ApiConfig.conversationsPath}/$id');
    return response.statusCode == 200;
  }
}

final chatApiServiceProvider = Provider<ChatApiService>(
  (Ref ref) => ChatApiService(ref.watch(dioClientProvider)),
);
