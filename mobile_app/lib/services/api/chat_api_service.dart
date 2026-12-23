import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/chat/models/chat_models.dart';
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
      title: (json['title'] ??
              _prettyTitle((json['action_name'] ?? 'Action').toString()))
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

  String get targetApp => (payload['target_app'] ?? '').toString().trim();

  String? get packageName {
    final dynamic raw = payload['package_name'];
    return raw is String && raw.trim().isNotEmpty ? raw.trim() : null;
  }

  Map<String, String> get automationFields {
    final dynamic raw = payload['fields'];
    if (raw is! Map) {
      return const <String, String>{};
    }
    final Map<String, String> clean = <String, String>{};
    raw.forEach((dynamic k, dynamic v) {
      final String val = (v ?? '').toString().trim();
      if (val.isNotEmpty) {
        clean[k.toString()] = val;
      }
    });
    return clean;
  }

  List<Map<String, dynamic>> get automationSteps {
    final dynamic raw = payload['steps'];
    if (raw is! List) {
      return const <Map<String, dynamic>>[];
    }
    return raw
        .whereType<Map<dynamic, dynamic>>()
        .map(
          (Map<dynamic, dynamic> step) => step.map(
            (dynamic k, dynamic v) => MapEntry<String, dynamic>(k.toString(), v),
          ),
        )
        .toList();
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
    this.audioBase64,
    this.action,
    this.source,
    this.conversation,
    this.extractedExcerpts = const <Map<String, String>>[],
    this.isTunnelError = false,
    this.isCancelled = false,
  });

  final bool success;
  final String message;
  final String? spokenReply;
  final String? detectedLang;
  final String? audioBase64;
  final AgentActionModel? action;
  final String? source;
  final ChatConversation? conversation;
  final List<Map<String, String>> extractedExcerpts;
  final bool isTunnelError;
  final bool isCancelled;
}

/// Communicates with the PHP backend chat, conversation history, voice-agent,
/// and automation endpoints.
class ChatApiService {
  ChatApiService(this._dioClient);

  final DioClient _dioClient;
  CancelToken? _activeCancelToken;
  String? _preferredModel;
  String _preferredLanguage = 'en-IN';

  void setPreferredModel(String? modelId) {
    final String? clean = modelId?.trim();
    _preferredModel = (clean == null || clean.isEmpty) ? null : clean;
  }

  void setPreferredLanguage(String? languageCode) {
    _preferredLanguage = normalizeLanguageCode(languageCode);
  }

  void cancelActiveTurn() {
    if (_activeCancelToken != null && !_activeCancelToken!.isCancelled) {
      _activeCancelToken!.cancel('Cancelled by user');
    }
  }

  /// Detects an explicit language switch, native script, or clear Romanized phrase
  /// from [text]. Returns null when [text] contains no strong language cue.
  static String? detectLanguageFromText(String text) {
    final String trimmed = text.trim();
    if (trimmed.isEmpty) {
      return null;
    }

    final RegExpMatch? explicitAscii = RegExp(
      r'\b(?:translate\s+(?:to|into)|switch\s+(?:to|into)|reply\s+in|speak\s+in|talk\s+in|answer\s+in|chat\s+in|respond\s+in|in)\s+(english|tamil|tanglish|malayalam|telugu|hindi)\b',
      caseSensitive: false,
    ).firstMatch(trimmed);
    if (explicitAscii != null) {
      return switch (explicitAscii.group(1)!.toLowerCase()) {
        'english' => 'en-IN',
        'tamil' => 'ta-IN',
        'malayalam' => 'ml-IN',
        'telugu' => 'te-IN',
        'hindi' => 'hi-IN',
        'tanglish' => 'tanglish',
        _ => 'en-IN',
      };
    }

    if (RegExp(
      r'(?:ஆங்கிலம்|இங்கிலீஷ்|इंग्लिश|अंग्रेजी|ఇంగ్లీష్|ഇംഗ്ലീഷ്)',
    ).hasMatch(trimmed)) {
      return 'en-IN';
    }
    if (RegExp(r'(?:தமிழ்|தமிழில்|तमिल|తమిళం|തമിഴ്)').hasMatch(trimmed)) {
      return 'ta-IN';
    }
    if (RegExp(r'(?:हिन्दी|हिंदी|ஹிந்தி|இந்தி|హిందీ|ഹിന്ദി)').hasMatch(trimmed)) {
      return 'hi-IN';
    }
    if (RegExp(r'(?:తెలుగు|தெலுங்கு|तेलुगु|തെലുങ്ക്)').hasMatch(trimmed)) {
      return 'te-IN';
    }
    if (RegExp(r'(?:മലയാളം|மலையாளம்|मलयालम|మలయాళం)').hasMatch(trimmed)) {
      return 'ml-IN';
    }

    if (RegExp(r'[\u0B80-\u0BFF]').hasMatch(trimmed)) return 'ta-IN';
    if (RegExp(r'[\u0D00-\u0D7F]').hasMatch(trimmed)) return 'ml-IN';
    if (RegExp(r'[\u0C00-\u0C7F]').hasMatch(trimmed)) return 'te-IN';
    if (RegExp(r'[\u0900-\u097F]').hasMatch(trimmed)) return 'hi-IN';

    if (RegExp(
      r'\b(?:tamil\s+la(?:\s+(?:pesu|sollu))?|nalla\s+iruk[a-z]*|nallairuk[a-z]*|epdi\s+iruk[a-z]*|eppadi\s+iruk[a-z]*|enna\s+pan[dr][a-z]*|saptiy[a-z]*|saptingal[a-z]*|sollunga|nallark[a-z]*)\b',
      caseSensitive: false,
    ).hasMatch(trimmed)) {
      return 'tanglish';
    }
    if (RegExp(
      r'\b(?:hindi\s+(?:me|mein)(?:\s+(?:bolo|batao))?|kaise\s+ho|kya\s+haal(?:\s+hai)?|bataiye)\b',
      caseSensitive: false,
    ).hasMatch(trimmed)) {
      return 'hi-IN';
    }
    if (RegExp(
      r'\b(?:telugu\s+lo(?:\s+(?:cheppu|matladu))?|ela\s+unnaru|bagunnara)\b',
      caseSensitive: false,
    ).hasMatch(trimmed)) {
      return 'te-IN';
    }
    if (RegExp(
      r'\b(?:malayalamil(?:\s+parayu)?|engane\s+und|sukhamano)\b',
      caseSensitive: false,
    ).hasMatch(trimmed)) {
      return 'ml-IN';
    }

    return null;
  }

  static String normalizeLanguageCode(String? code) {
    return switch ((code ?? '').trim().toLowerCase()) {
      'ta-in' || 'ta' => 'ta-IN',
      'ml-in' || 'ml' => 'ml-IN',
      'te-in' || 'te' => 'te-IN',
      'hi-in' || 'hi' => 'hi-IN',
      'tanglish' => 'tanglish',
      _ => 'en-IN',
    };
  }

  static String resolveRequestLanguage(
    String text, {
    String preferred = 'en-IN',
  }) {
    final String? detected = detectLanguageFromText(text);
    if (detected != null) {
      return detected;
    }

    return normalizeLanguageCode(preferred);
  }

  static String cleanDisplayReply(String raw) {
    String text = raw.trim();
    if (text.startsWith('{') && text.endsWith('}')) {
      try {
        final dynamic decoded = jsonDecode(text);
        if (decoded is Map<String, dynamic>) {
          for (final String key in const <String>[
            'spoken_reply',
            'reply',
            'message',
            'text',
          ]) {
            final dynamic val = decoded[key];
            if (val is String && val.trim().isNotEmpty) {
              text = val.trim();
              break;
            }
          }
        }
      } catch (_) {}
    }

    text = text.replaceAll(
      RegExp(r'<think>[\s\S]*?</think>', caseSensitive: false),
      '',
    );
    text = text.replaceAll(
      RegExp(r'<think>[\s\S]*$', caseSensitive: false),
      '',
    );
    text = text.replaceAll(
      RegExp(r'\[\[ACTION:\s*\{.*?\}\s*\]\]', caseSensitive: false, dotAll: true),
      '',
    );
    text = text.replaceAll(
      RegExp(r'\[\[ACTION:[\s\S]*$', caseSensitive: false),
      '',
    );
    text = text.replaceFirst(
      RegExp(r'^\s*"?(?:spoken_reply|reply)"?\s*:\s*', caseSensitive: false),
      '',
    );
    text = text.replaceFirst(
      RegExp(r'\s+(?:en-IN|en-US|ta-IN|ml-IN|te-IN|hi-IN)\s*$'),
      '',
    );
    text = text.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (text.startsWith('"') && text.endsWith('"') && text.length >= 2) {
      text = text.substring(1, text.length - 1).trim();
    }
    return text;
  }

  /// Cleans JSON/thinking/action wrappers while preserving Markdown formatting
  /// (`#` headings, bullet lists, tables, line breaks, and fenced code blocks).
  static String cleanMarkdownReply(String raw) {
    String text = raw.trim();
    if (text.startsWith('{') && text.endsWith('}')) {
      try {
        final dynamic decoded = jsonDecode(text);
        if (decoded is Map<String, dynamic>) {
          for (final String key in const <String>[
            'reply',
            'spoken_reply',
            'message',
            'text',
          ]) {
            final dynamic val = decoded[key];
            if (val is String && val.trim().isNotEmpty) {
              text = val.trim();
              break;
            }
          }
        }
      } catch (_) {}
    }

    text = text.replaceAll(
      RegExp(r'<think>[\s\S]*?</think>', caseSensitive: false),
      '',
    );
    text = text.replaceAll(
      RegExp(r'<think>[\s\S]*$', caseSensitive: false),
      '',
    );
    text = text.replaceAll(
      RegExp(r'\[\[ACTION:\s*\{.*?\}\s*\]\]', caseSensitive: false, dotAll: true),
      '',
    );
    text = text.replaceAll(
      RegExp(r'\[\[ACTION:[\s\S]*$', caseSensitive: false),
      '',
    );
    text = text.replaceFirst(
      RegExp(r'^\s*"?(?:spoken_reply|reply)"?\s*:\s*', caseSensitive: false),
      '',
    );
    text = text.replaceFirst(
      RegExp(r'[ \t]+(?:en-IN|en-US|ta-IN|ml-IN|te-IN|hi-IN)\s*$'),
      '',
    );
    text = text.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    text = text.replaceAll(RegExp(r'\n{3,}'), '\n\n').trim();
    if (text.startsWith('"') && text.endsWith('"') && text.length >= 2) {
      text = text.substring(1, text.length - 1).trim();
    }
    return text;
  }

  Future<ChatApiResponse> sendMessage(
    String text, {
    int? conversationId,
    List<Map<String, String>> history = const <Map<String, String>>[],
  }) {
    final Map<String, dynamic> payload = <String, dynamic>{
      'message': text,
      'history': history,
      'language': resolveRequestLanguage(text, preferred: _preferredLanguage),
    };
    if (conversationId != null && conversationId > 0) {
      payload['conversation_id'] = conversationId;
    }
    return _postTurn(ApiConfig.chatPath, payload);
  }

  /// Streams word-by-word replies via PHP `/api/chat/stream` (SSE), invoking
  /// [onPartialText] with accumulated Markdown. Automatically falls back to
  /// `sendMessage` (`/api/chat`) if streaming fails before yielding text.
  Future<ChatApiResponse> sendMessageStreaming(
    String text, {
    int? conversationId,
    List<Map<String, String>> history = const <Map<String, String>>[],
    void Function(String accumulatedMarkdown)? onPartialText,
  }) async {
    // Allow test fakes extending ChatApiService that only override sendMessage.
    if (runtimeType != ChatApiService) {
      return sendMessage(
        text,
        conversationId: conversationId,
        history: history,
      );
    }

    final CancelToken cancelToken = CancelToken();
    _activeCancelToken = cancelToken;

    final String requestLang =
        resolveRequestLanguage(text, preferred: _preferredLanguage);
    final Map<String, dynamic> requestBody = <String, dynamic>{
      'message': text,
      'history': history,
      'language': requestLang,
      if (conversationId != null && conversationId > 0)
        'conversation_id': conversationId,
      if (_preferredModel != null) 'model': _preferredModel,
    };

    final StringBuffer tokenBuffer = StringBuffer();
    bool receivedTokens = false;
    Map<String, dynamic>? finalMetadata;
    String? streamErrorMsg;
    bool streamTunnelError = false;

    try {
      final Response<ResponseBody> response =
          await _dioClient.client.post<ResponseBody>(
        ApiConfig.chatStreamPath,
        data: requestBody,
        cancelToken: cancelToken,
        options: Options(
          responseType: ResponseType.stream,
          receiveTimeout: ApiConfig.streamTimeout,
          headers: const <String, String>{
            'Accept': 'text/event-stream',
          },
        ),
      );

      final ResponseBody? body = response.data;
      if (response.statusCode == 200 && body != null) {
        final Stream<String> lines = utf8.decoder
            .bind(body.stream.cast<List<int>>())
            .transform(const LineSplitter());

        await for (final String line in lines) {
          if (cancelToken.isCancelled) {
            break;
          }
          final String trimmed = line.trim();
          if (trimmed.isEmpty ||
              trimmed.startsWith(':') ||
              trimmed.startsWith('event:')) {
            continue;
          }
          if (!trimmed.startsWith('data:')) {
            continue;
          }
          final String rawData = trimmed.substring(5).trimLeft();
          if (rawData.isEmpty) {
            continue;
          }
          if (rawData == '[DONE]') {
            break;
          }

          if (rawData.startsWith('{')) {
            try {
              final dynamic parsed = jsonDecode(rawData);
              if (parsed is Map<String, dynamic>) {
                if (parsed['error'] is String &&
                    (parsed['error'] as String).trim().isNotEmpty) {
                  streamErrorMsg = (parsed['error'] as String).trim();
                  final int? errCode = parsed['status_code'] is num
                      ? (parsed['status_code'] as num).toInt()
                      : null;
                  streamTunnelError = errCode == 502 ||
                      errCode == 503 ||
                      errCode == 504 ||
                      streamErrorMsg.toLowerCase().contains('tunnel') ||
                      streamErrorMsg.toLowerCase().contains('ai service');
                  break;
                }
                if (parsed['done'] == true) {
                  finalMetadata = parsed;
                  continue;
                }
                String delta = '';
                for (final String k in const <String>[
                  'token',
                  'delta',
                  'chunk',
                  'text',
                  'content',
                ]) {
                  if (parsed[k] is String && (parsed[k] as String).isNotEmpty) {
                    delta = parsed[k] as String;
                    break;
                  }
                }
                if (delta.isNotEmpty) {
                  tokenBuffer.write(delta);
                  receivedTokens = true;
                  final String preview =
                      cleanMarkdownReply(tokenBuffer.toString());
                  if (preview.isNotEmpty) {
                    onPartialText?.call(preview);
                  }
                }
              }
            } catch (_) {
              // Ignore malformed partial frame
            }
          } else {
            tokenBuffer.write(rawData);
            receivedTokens = true;
            final String preview = cleanMarkdownReply(tokenBuffer.toString());
            if (preview.isNotEmpty) {
              onPartialText?.call(preview);
            }
          }
        }

        if (cancelToken.isCancelled) {
          final String partial = cleanMarkdownReply(tokenBuffer.toString());
          return ChatApiResponse(
            success: false,
            isCancelled: true,
            message: partial.isNotEmpty ? partial : 'Generation stopped.',
          );
        }

        if (streamErrorMsg != null && !receivedTokens) {
          if (!streamTunnelError) {
            return await sendMessage(
              text,
              conversationId: conversationId,
              history: history,
            );
          }
          return ChatApiResponse(
            success: false,
            message: streamErrorMsg,
            isTunnelError: streamTunnelError,
          );
        }

        final String finalRaw = (finalMetadata?['reply'] is String &&
                (finalMetadata!['reply'] as String).trim().isNotEmpty)
            ? finalMetadata['reply'] as String
            : tokenBuffer.toString();
        final String cleanMessage = cleanMarkdownReply(finalRaw);

        if (cleanMessage.isNotEmpty) {
          final String spokenRaw = (finalMetadata?['spoken_reply'] is String &&
                  (finalMetadata!['spoken_reply'] as String).trim().isNotEmpty)
              ? finalMetadata['spoken_reply'] as String
              : cleanMessage;
          final dynamic rawAction =
              finalMetadata?['action'] ?? finalMetadata?['ui_action'];
          final dynamic rawConvo = finalMetadata?['conversation'];

          return ChatApiResponse(
            success: true,
            message: cleanMessage,
            spokenReply: cleanDisplayReply(spokenRaw),
            detectedLang:
                finalMetadata?['detected_lang'] as String? ?? requestLang,
            audioBase64: finalMetadata?['audio_base64'] as String?,
            action: rawAction is Map<String, dynamic>
                ? AgentActionModel.fromJson(rawAction)
                : null,
            conversation: rawConvo is Map<String, dynamic>
                ? ChatConversation.fromJson(rawConvo)
                : null,
          );
        }
      }
    } on DioException catch (error) {
      if (CancelToken.isCancel(error)) {
        final String partial = cleanMarkdownReply(tokenBuffer.toString());
        return ChatApiResponse(
          success: false,
          isCancelled: true,
          message: partial.isNotEmpty ? partial : 'Generation stopped.',
        );
      }
      // Fall back to /api/chat on streaming endpoint errors before tokens arrive
    } catch (_) {
      // Fall back cleanly to /api/chat
    } finally {
      if (identical(_activeCancelToken, cancelToken)) {
        _activeCancelToken = null;
      }
    }

    return sendMessage(
      text,
      conversationId: conversationId,
      history: history,
    );
  }

  /// Uploads `.pdf`, `.txt`, `.md`, `.py`, or `.php` to PHP `/api/chat/file`
  /// (`multipart/form-data`), falling back to JSON base64 `/api/chat` if unavailable.
  Future<ChatApiResponse> sendChatFile(
    String text, {
    required ChatAttachment file,
    int? conversationId,
    List<Map<String, String>> history = const <Map<String, String>>[],
  }) async {
    final CancelToken cancelToken = CancelToken();
    _activeCancelToken = cancelToken;

    try {
      final MultipartFile multipartFile;
      if (file.bytes != null) {
        multipartFile = MultipartFile.fromBytes(
          file.bytes!,
          filename: file.name,
        );
      } else if (!kIsWeb && file.path != null && file.path!.trim().isNotEmpty) {
        multipartFile = await MultipartFile.fromFile(
          file.path!,
          filename: file.name,
        );
      } else {
        return await sendMessageWithAttachments(
          text,
          conversationId: conversationId,
          history: history,
          attachments: <ChatAttachment>[file],
        );
      }

      final String resolvedLang =
          resolveRequestLanguage(text, preferred: _preferredLanguage);
      final FormData formData = FormData.fromMap(<String, dynamic>{
        'file': multipartFile,
        'message': text,
        'language': resolvedLang,
        'history': jsonEncode(history),
        if (conversationId != null && conversationId > 0)
          'conversation_id': conversationId.toString(),
        if (_preferredModel != null) 'model': _preferredModel,
      });

      final Response<dynamic> response = await _dioClient.client.post<dynamic>(
        ApiConfig.chatFilePath,
        data: formData,
        cancelToken: cancelToken,
        options: Options(
          contentType: Headers.multipartFormDataContentType,
          receiveTimeout: ApiConfig.streamTimeout,
        ),
      );

      final dynamic body = response.data;
      if (response.statusCode == 200 && body is Map<String, dynamic>) {
        final ChatApiResponse? parsed = _parseSuccessBody(body);
        if (parsed != null) {
          return parsed;
        }
      }
      return await sendMessageWithAttachments(
        text,
        conversationId: conversationId,
        history: history,
        attachments: <ChatAttachment>[file],
      );
    } on DioException catch (error) {
      if (CancelToken.isCancel(error)) {
        return const ChatApiResponse(
          success: false,
          isCancelled: true,
          message: 'Generation stopped.',
        );
      }
      final int? status = error.response?.statusCode;
      if (status == 404 || status == 405) {
        return sendMessageWithAttachments(
          text,
          conversationId: conversationId,
          history: history,
          attachments: <ChatAttachment>[file],
        );
      }
      final dynamic data = error.response?.data;
      if (data is Map<String, dynamic> && data['error'] is String) {
        final String errMsg = data['error'] as String;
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
        message: 'Failed to process uploaded file (${file.name}).',
      );
    } catch (_) {
      return sendMessageWithAttachments(
        text,
        conversationId: conversationId,
        history: history,
        attachments: <ChatAttachment>[file],
      );
    } finally {
      if (identical(_activeCancelToken, cancelToken)) {
        _activeCancelToken = null;
      }
    }
  }

  Future<ChatApiResponse> sendMessageWithAttachments(
    String text, {
    int? conversationId,
    List<Map<String, String>> history = const <Map<String, String>>[],
    List<ChatAttachment> attachments = const <ChatAttachment>[],
  }) {
    if (attachments.isEmpty) {
      return sendMessage(
        text,
        conversationId: conversationId,
        history: history,
      );
    }
    final List<Map<String, dynamic>> serializedAttachments =
        attachments.map((ChatAttachment file) {
      final bool includeBytes =
          file.bytes != null && file.bytes!.length <= 4 * 1024 * 1024;
      return <String, dynamic>{
        'name': file.name,
        'kind': file.kind.name,
        if (file.extension != null) 'extension': file.extension,
        if (file.sizeBytes != null) 'size_bytes': file.sizeBytes,
        if (file.textExcerpt != null && file.textExcerpt!.trim().isNotEmpty)
          'text_excerpt': file.textExcerpt,
        if (includeBytes) 'content_base64': base64Encode(file.bytes!),
      };
    }).toList();

    final Map<String, dynamic> payload = <String, dynamic>{
      'message': text,
      'history': history,
      'language': resolveRequestLanguage(text, preferred: _preferredLanguage),
      'attachments': serializedAttachments,
    };
    if (conversationId != null && conversationId > 0) {
      payload['conversation_id'] = conversationId;
    }
    return _postTurn(ApiConfig.chatPath, payload);
  }

  Future<ChatApiResponse> sendAgentTurn(
    String text, {
    List<Map<String, String>> history = const <Map<String, String>>[],
    String language = 'en-IN',
    String source = 'voice',
  }) {
    return _postTurn(
      ApiConfig.agentTurnPath,
      <String, dynamic>{
        'message': text,
        'history': history,
        'language': resolveRequestLanguage(text, preferred: language),
        'source': source,
      },
    );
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
      return (
        conversation: convo.copyWith(messages: messages),
        messages: messages,
      );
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

  ChatApiResponse? _parseSuccessBody(Map<String, dynamic> body) {
    final String rawDisplay =
        body['reply'] is String && (body['reply'] as String).trim().isNotEmpty
            ? body['reply'] as String
            : (body['spoken_reply'] is String
                ? body['spoken_reply'] as String
                : '');
    final String cleanMessage = cleanMarkdownReply(rawDisplay);
    if (cleanMessage.isEmpty) {
      return null;
    }

    final String rawSpoken = body['spoken_reply'] is String &&
            (body['spoken_reply'] as String).trim().isNotEmpty
        ? body['spoken_reply'] as String
        : rawDisplay;
    final String cleanSpoken = cleanDisplayReply(rawSpoken);

    final dynamic rawAction = body['action'] ?? body['ui_action'];
    final dynamic rawConvo = body['conversation'];
    final List<Map<String, String>> excerpts = <Map<String, String>>[];
    final dynamic rawExcerpts = body['extracted_excerpts'];
    if (rawExcerpts is List) {
      for (final dynamic entry in rawExcerpts) {
        if (entry is Map &&
            entry['name'] is String &&
            entry['excerpt'] is String) {
          excerpts.add(<String, String>{
            'name': entry['name'] as String,
            'excerpt': entry['excerpt'] as String,
          });
        }
      }
    }
    return ChatApiResponse(
      success: true,
      message: cleanMessage,
      spokenReply: cleanSpoken.isNotEmpty ? cleanSpoken : cleanMessage,
      detectedLang: body['detected_lang'] as String? ?? 'en-IN',
      audioBase64: body['audio_base64'] as String?,
      action: rawAction is Map<String, dynamic>
          ? AgentActionModel.fromJson(rawAction)
          : null,
      source: body['source'] as String?,
      conversation: rawConvo is Map<String, dynamic>
          ? ChatConversation.fromJson(rawConvo)
          : null,
      extractedExcerpts: excerpts,
    );
  }

  Future<ChatApiResponse> _postTurn(
    String path,
    Map<String, dynamic> payload,
  ) async {
    final CancelToken cancelToken = CancelToken();
    _activeCancelToken = cancelToken;
    final Map<String, dynamic> requestBody = <String, dynamic>{
      ...payload,
      if (_preferredModel != null) 'model': _preferredModel,
    };
    try {
      final Response<dynamic> response = await _dioClient.client.post<dynamic>(
        path,
        data: requestBody,
        cancelToken: cancelToken,
        options: Options(receiveTimeout: ApiConfig.chatTimeout),
      );

      final dynamic body = response.data;
      if (response.statusCode == 200 && body is Map<String, dynamic>) {
        final ChatApiResponse? parsed = _parseSuccessBody(body);
        if (parsed != null) {
          return parsed;
        }
      }

      return const ChatApiResponse(
        success: false,
        message: 'Unexpected response from PHP backend.',
      );
    } on DioException catch (error) {
      if (CancelToken.isCancel(error)) {
        return const ChatApiResponse(
          success: false,
          isCancelled: true,
          message: 'Generation stopped.',
        );
      }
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
      if (error.type == DioExceptionType.receiveTimeout ||
          error.type == DioExceptionType.sendTimeout) {
        return ChatApiResponse(
          success: false,
          message:
              'PHP backend at ${ApiConfig.baseUrl} is reachable, but the AI model took too long to reply. Please try again.',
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
    } finally {
      if (identical(_activeCancelToken, cancelToken)) {
        _activeCancelToken = null;
      }
    }
  }
}

final chatApiServiceProvider = Provider<ChatApiService>(
  (Ref ref) => ChatApiService(ref.watch(dioClientProvider)),
);
