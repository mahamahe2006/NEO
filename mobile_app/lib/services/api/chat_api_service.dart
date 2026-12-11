import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'api_config.dart';
import 'dio_client.dart';

/// Structured automation action returned by the PHP agent controller.
class AgentActionModel {
  const AgentActionModel({
    this.id,
    required this.name,
    required this.title,
    required this.subtitle,
    required this.payload,
    required this.requiresApproval,
    required this.approvalStatus,
    required this.executionStatus,
    this.createdAt,
  });

  factory AgentActionModel.fromJson(Map<String, dynamic> json) {
    final dynamic rawPayload = json['payload'];
    final Map<String, dynamic> payloadMap = rawPayload is Map
        ? rawPayload.map(
            (dynamic k, dynamic v) => MapEntry<String, dynamic>(k.toString(), v),
          )
        : <String, dynamic>{};

    return AgentActionModel(
      id: json['id'] is num ? (json['id'] as num).toInt() : null,
      name: (json['name'] ?? json['action_name'] ?? 'custom_action').toString(),
      title: (json['title'] ?? _prettyTitle((json['action_name'] ?? 'Action').toString()))
          .toString(),
      subtitle: (json['subtitle'] ??
              payloadMap['task'] ??
              payloadMap['query'] ??
              payloadMap['url'] ??
              '')
          .toString(),
      payload: payloadMap,
      requiresApproval: json['requires_approval'] == true,
      approvalStatus: (json['approval_status'] ?? 'approved').toString(),
      executionStatus: (json['execution_status'] ?? 'queued').toString(),
      createdAt: json['created_at']?.toString(),
    );
  }

  static String _prettyTitle(String rawName) {
    return rawName
        .split('_')
        .where((String s) => s.isNotEmpty)
        .map((String s) => '${s[0].toUpperCase()}${s.substring(1)}')
        .join(' ');
  }

  final int? id;
  final String name;
  final String title;
  final String subtitle;
  final Map<String, dynamic> payload;
  final bool requiresApproval;
  final String approvalStatus;
  final String executionStatus;
  final String? createdAt;

  String? get actionUrl {
    final dynamic url = payload['url'];
    return url is String && url.trim().isNotEmpty ? url.trim() : null;
  }

  List<AgentActionModel> get listedItems {
    final dynamic items = payload['items'];
    if (items is! List) {
      return const <AgentActionModel>[];
    }
    return items
        .whereType<Map<String, dynamic>>()
        .map(AgentActionModel.fromJson)
        .toList();
  }
}

/// Result of calling PHP `/api/chat` or `/api/agent/turn`.
class ChatApiResponse {
  const ChatApiResponse({
    required this.success,
    required this.message,
    this.spokenReply,
    this.detectedLang,
    this.action,
    this.source,
    this.isTunnelError = false,
  });

  final bool success;
  final String message;
  final String? spokenReply;
  final String? detectedLang;
  final AgentActionModel? action;
  final String? source;
  final bool isTunnelError;
}

/// Communicates with the PHP backend chat, voice-agent, and automation endpoints.
class ChatApiService {
  ChatApiService(this._dioClient);

  final DioClient _dioClient;

  Future<ChatApiResponse> sendMessage(
    String text, {
    List<Map<String, String>> history = const <Map<String, String>>[],
    String language = 'auto',
  }) {
    return _postTurn(
      ApiConfig.chatPath,
      <String, dynamic>{
        'message': text,
        'history': history,
        'language': language,
      },
    );
  }

  Future<ChatApiResponse> sendAgentTurn(
    String text, {
    List<Map<String, String>> history = const <Map<String, String>>[],
    String language = 'auto',
    String source = 'voice',
  }) {
    return _postTurn(
      ApiConfig.agentTurnPath,
      <String, dynamic>{
        'message': text,
        'history': history,
        'language': language,
        'source': source,
      },
    );
  }

  Future<List<Map<String, String>>> fetchChatHistory({int limit = 30}) async {
    try {
      final Response<dynamic> response = await _dioClient.client.get<dynamic>(
        ApiConfig.chatHistoryPath,
        queryParameters: <String, dynamic>{'limit': limit},
      );
      final dynamic body = response.data;
      if (response.statusCode == 200 &&
          body is Map<String, dynamic> &&
          body['messages'] is List) {
        return (body['messages'] as List<dynamic>)
            .whereType<Map<String, dynamic>>()
            .map((Map<String, dynamic> m) => <String, String>{
                  'role': (m['role'] ?? 'assistant').toString(),
                  'content': (m['content'] ?? '').toString(),
                })
            .where((Map<String, String> m) => m['content']!.trim().isNotEmpty)
            .toList();
      }
      return const <Map<String, String>>[];
    } catch (_) {
      return const <Map<String, String>>[];
    }
  }

  Future<({bool success, String message})> updateAiTunnelUrl(String url) async {
    try {
      final Response<dynamic> response = await _dioClient.client.post<dynamic>(
        ApiConfig.aiTunnelPath,
        data: <String, dynamic>{'url': url.trim()},
      );
      final dynamic body = response.data;
      if (response.statusCode == 200 && body is Map<String, dynamic>) {
        return (
          success: body['success'] == true,
          message: (body['message'] ?? 'AI tunnel updated.').toString(),
        );
      }
      return (success: false, message: 'Unable to update AI tunnel URL.');
    } on DioException catch (error) {
      final dynamic data = error.response?.data;
      if (data is Map<String, dynamic> && data['message'] is String) {
        return (success: false, message: data['message'] as String);
      }
      if (data is Map<String, dynamic> && data['error'] is String) {
        return (success: false, message: data['error'] as String);
      }
      return (success: false, message: 'Failed to reach PHP backend.');
    } catch (_) {
      return (success: false, message: 'Failed to update AI tunnel URL.');
    }
  }

  Future<List<AgentActionModel>> fetchSavedActions({
    String? actionName,
    int limit = 15,
  }) async {
    try {
      final Response<dynamic> response = await _dioClient.client.get<dynamic>(
        ApiConfig.actionsPath,
        queryParameters: <String, dynamic>{
          'limit': limit,
          if (actionName != null && actionName.isNotEmpty)
            'action_name': actionName,
        },
      );
      final dynamic body = response.data;
      if (response.statusCode == 200 &&
          body is Map<String, dynamic> &&
          body['actions'] is List) {
        return (body['actions'] as List<dynamic>)
            .whereType<Map<String, dynamic>>()
            .map(AgentActionModel.fromJson)
            .toList();
      }
      return const <AgentActionModel>[];
    } catch (_) {
      return const <AgentActionModel>[];
    }
  }

  Future<({bool success, String message})> updateActionStatus(
    int actionId, {
    String? approvalStatus,
    String? executionStatus,
  }) async {
    try {
      final Response<dynamic> response = await _dioClient.client.post<dynamic>(
        ApiConfig.actionStatusPath,
        data: <String, dynamic>{
          'action_id': actionId,
          'approval_status': ?approvalStatus,
          'execution_status': ?executionStatus,
        },
      );
      final dynamic body = response.data;
      if (response.statusCode == 200 && body is Map<String, dynamic>) {
        return (
          success: body['success'] == true,
          message: (body['message'] ?? 'Action updated.').toString(),
        );
      }
      return (success: false, message: 'Failed to update action status.');
    } on DioException catch (error) {
      final dynamic data = error.response?.data;
      if (data is Map<String, dynamic> && data['error'] is String) {
        return (success: false, message: data['error'] as String);
      }
      return (success: false, message: 'Unable to update action status.');
    } catch (_) {
      return (success: false, message: 'Unable to update action status.');
    }
  }

  Future<ChatApiResponse> _postTurn(
    String path,
    Map<String, dynamic> payload,
  ) async {
    try {
      final Response<dynamic> response = await _dioClient.client.post<dynamic>(
        path,
        data: payload,
        options: Options(receiveTimeout: ApiConfig.chatTimeout),
      );

      final dynamic body = response.data;
      if (response.statusCode == 200 &&
          body is Map<String, dynamic> &&
          body['reply'] is String) {
        final dynamic rawAction = body['action'];
        final AgentActionModel? parsedAction = rawAction is Map<String, dynamic>
            ? AgentActionModel.fromJson(rawAction)
            : null;

        return ChatApiResponse(
          success: true,
          message: body['reply'] as String,
          spokenReply: body['spoken_reply'] is String
              ? body['spoken_reply'] as String
              : body['reply'] as String,
          detectedLang: body['detected_lang'] as String?,
          action: parsedAction,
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
        final String errMsg = data['error'] as String;
        final int? status = error.response?.statusCode;
        final bool tunnelDown = status == 502 ||
            status == 503 ||
            status == 504 ||
            errMsg.toLowerCase().contains('tunnel') ||
            errMsg.toLowerCase().contains('ai service');
        return ChatApiResponse(
          success: false,
          message: errMsg,
          isTunnelError: tunnelDown,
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
