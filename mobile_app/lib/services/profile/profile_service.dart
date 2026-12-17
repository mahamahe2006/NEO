import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../api/api_config.dart';
import '../api/dio_client.dart';

/// User personal information stored in MySQL (`users` + `user_personal_info` + `user_preferences`).
class PersonalInfoModel {
  const PersonalInfoModel({
    required this.id,
    required this.fullName,
    required this.email,
    this.nickname,
    this.phone,
    this.city,
    this.occupation,
    this.dateOfBirth,
    this.emergencyContact,
    this.bio,
    this.preferredLanguage = 'en-IN',
    this.updatedAt = '',
  });

  final int id;
  final String fullName;
  final String email;
  final String? nickname;
  final String? phone;
  final String? city;
  final String? occupation;
  final String? dateOfBirth;
  final String? emergencyContact;
  final String? bio;
  final String preferredLanguage;
  final String updatedAt;

  factory PersonalInfoModel.fromJson(Map<String, dynamic> json) {
    final dynamic rawId = json['id'];
    final int id = rawId is int
        ? rawId
        : (rawId is String ? int.tryParse(rawId) ?? 0 : 0);
    return PersonalInfoModel(
      id: id,
      fullName: (json['fullName'] ?? json['name'] ?? '').toString(),
      email: (json['email'] ?? '').toString(),
      nickname: _nullableStr(json['nickname']),
      phone: _nullableStr(json['phone']),
      city: _nullableStr(json['city']),
      occupation: _nullableStr(json['occupation']),
      dateOfBirth: _nullableStr(json['dateOfBirth'] ?? json['date_of_birth']),
      emergencyContact:
          _nullableStr(json['emergencyContact'] ?? json['emergency_contact']),
      bio: _nullableStr(json['bio']),
      preferredLanguage:
          _nullableStr(json['preferredLanguage'] ?? json['preferred_language']) ??
              'en-IN',
      updatedAt: (json['updatedAt'] ?? '').toString(),
    );
  }

  static String? _nullableStr(dynamic raw) {
    if (raw == null) return null;
    final String value = raw.toString().trim();
    return value.isEmpty ? null : value;
  }
}

/// Personal fact stored in MySQL `user_memories` and grounded into AI turns.
class UserMemoryItem {
  const UserMemoryItem({
    required this.id,
    required this.memoryText,
    required this.category,
    required this.createdAt,
  });

  final int id;
  final String memoryText;
  final String category;
  final String createdAt;

  factory UserMemoryItem.fromJson(Map<String, dynamic> json) {
    final dynamic rawId = json['id'];
    return UserMemoryItem(
      id: rawId is int ? rawId : int.tryParse(rawId.toString()) ?? 0,
      memoryText: (json['memory_text'] ?? json['memoryText'] ?? '').toString(),
      category: (json['category'] ?? 'personal').toString(),
      createdAt: (json['created_at'] ?? json['createdAt'] ?? '').toString(),
    );
  }
}

/// Live per-user MySQL database activity counts.
class DatabaseStatsModel {
  const DatabaseStatsModel({
    this.conversationsCount = 0,
    this.messagesCount = 0,
    this.savedActionsCount = 0,
  });

  final int conversationsCount;
  final int messagesCount;
  final int savedActionsCount;

  factory DatabaseStatsModel.fromJson(Map<String, dynamic> json) {
    int parseInt(dynamic v) =>
        v is int ? v : int.tryParse((v ?? '0').toString()) ?? 0;
    return DatabaseStatsModel(
      conversationsCount: parseInt(json['conversationsCount']),
      messagesCount: parseInt(json['messagesCount']),
      savedActionsCount: parseInt(json['savedActionsCount']),
    );
  }
}

/// Combined response payload from `GET /api/profile` & `POST /api/profile`.
class PersonalProfileResult {
  const PersonalProfileResult({
    required this.success,
    required this.message,
    this.profile,
    this.memories = const <UserMemoryItem>[],
    this.stats = const DatabaseStatsModel(),
    this.requiresAuth = false,
  });

  final bool success;
  final String message;
  final PersonalInfoModel? profile;
  final List<UserMemoryItem> memories;
  final DatabaseStatsModel stats;
  final bool requiresAuth;
}

/// Client service communicating with PHP MySQL `/api/profile` endpoints.
class ProfileService {
  ProfileService(this._dioClient);

  final DioClient _dioClient;

  Future<PersonalProfileResult> fetchProfile() async {
    try {
      final Response<dynamic> response =
          await _dioClient.client.get<dynamic>(ApiConfig.profilePath);
      return _parseSnapshotResponse(response, 'Personal info loaded from MySQL.');
    } on DioException catch (error) {
      return _mapDioError(error, 'Unable to load personal information.');
    } catch (_) {
      return const PersonalProfileResult(
        success: false,
        message: 'Unexpected error while loading personal information.',
      );
    }
  }

  Future<PersonalProfileResult> updateProfile({
    required String fullName,
    String? nickname,
    String? phone,
    String? city,
    String? occupation,
    String? dateOfBirth,
    String? emergencyContact,
    String? bio,
    String? preferredLanguage,
  }) async {
    try {
      final Response<dynamic> response = await _dioClient.client.post<dynamic>(
        ApiConfig.profilePath,
        data: <String, dynamic>{
          'fullName': fullName.trim(),
          'nickname': nickname?.trim() ?? '',
          'phone': phone?.trim() ?? '',
          'city': city?.trim() ?? '',
          'occupation': occupation?.trim() ?? '',
          'dateOfBirth': dateOfBirth?.trim() ?? '',
          'emergencyContact': emergencyContact?.trim() ?? '',
          'bio': bio?.trim() ?? '',
          if (preferredLanguage != null && preferredLanguage.trim().isNotEmpty)
            'preferredLanguage': preferredLanguage.trim(),
        },
      );
      return _parseSnapshotResponse(
        response,
        'Personal information saved to MySQL.',
      );
    } on DioException catch (error) {
      return _mapDioError(error, 'Unable to save personal information.');
    } catch (_) {
      return const PersonalProfileResult(
        success: false,
        message: 'Unexpected error while saving personal information.',
      );
    }
  }

  Future<({bool success, String message, UserMemoryItem? memory})> addMemory(
    String memoryText, {
    String category = 'personal',
  }) async {
    try {
      final Response<dynamic> response = await _dioClient.client.post<dynamic>(
        ApiConfig.profileMemoriesPath,
        data: <String, dynamic>{
          'memory_text': memoryText.trim(),
          'category': category,
        },
      );
      final dynamic body = response.data;
      if ((response.statusCode == 200 || response.statusCode == 201) &&
          body is Map<String, dynamic> &&
          body['success'] == true) {
        final dynamic rawMem = body['memory'];
        return (
          success: true,
          message: (body['message'] ?? 'Saved to personal memory.').toString(),
          memory: rawMem is Map<String, dynamic>
              ? UserMemoryItem.fromJson(rawMem)
              : null,
        );
      }
      return (
        success: false,
        message: 'Unable to save personal memory.',
        memory: null,
      );
    } on DioException catch (error) {
      final PersonalProfileResult mapped =
          _mapDioError(error, 'Unable to save personal memory.');
      return (success: false, message: mapped.message, memory: null);
    } catch (_) {
      return (
        success: false,
        message: 'Unexpected error while saving memory.',
        memory: null,
      );
    }
  }

  Future<({bool success, String message})> deleteMemory(int id) async {
    try {
      final Response<dynamic> response = await _dioClient.client
          .delete<dynamic>('${ApiConfig.profileMemoriesPath}/$id');
      final dynamic body = response.data;
      if (response.statusCode == 200 &&
          body is Map<String, dynamic> &&
          body['success'] == true) {
        return (
          success: true,
          message: (body['message'] ?? 'Personal memory removed.').toString(),
        );
      }
      return (success: false, message: 'Unable to delete memory.');
    } on DioException catch (error) {
      final PersonalProfileResult mapped =
          _mapDioError(error, 'Unable to delete memory.');
      return (success: false, message: mapped.message);
    } catch (_) {
      return (success: false, message: 'Unexpected error while deleting memory.');
    }
  }

  PersonalProfileResult _parseSnapshotResponse(
    Response<dynamic> response,
    String fallbackMessage,
  ) {
    final dynamic body = response.data;
    if (response.statusCode == 200 &&
        body is Map<String, dynamic> &&
        body['profile'] is Map<String, dynamic>) {
      final PersonalInfoModel profile = PersonalInfoModel.fromJson(
        body['profile'] as Map<String, dynamic>,
      );
      final List<dynamic> rawMemories =
          (body['memories'] as List<dynamic>?) ?? const <dynamic>[];
      final List<UserMemoryItem> memories = rawMemories
          .whereType<Map<String, dynamic>>()
          .map(UserMemoryItem.fromJson)
          .toList();
      final dynamic rawStats = body['stats'];
      final DatabaseStatsModel stats = rawStats is Map<String, dynamic>
          ? DatabaseStatsModel.fromJson(rawStats)
          : const DatabaseStatsModel();
      return PersonalProfileResult(
        success: true,
        message: (body['message'] ?? fallbackMessage).toString(),
        profile: profile,
        memories: memories,
        stats: stats,
      );
    }

    return PersonalProfileResult(
      success: false,
      message: 'Unexpected response from profile service.',
    );
  }

  PersonalProfileResult _mapDioError(DioException error, String fallback) {
    final int? code = error.response?.statusCode;
    final dynamic rawData = error.response?.data;
    Map<String, dynamic>? parsed;
    if (rawData is Map<String, dynamic>) {
      parsed = rawData;
    } else if (rawData is String && rawData.trim().isNotEmpty) {
      try {
        final dynamic decoded = jsonDecode(rawData);
        if (decoded is Map<String, dynamic>) {
          parsed = decoded;
        }
      } catch (_) {}
    }
    final String? serverMsg =
        (parsed?['error'] as String?) ?? (parsed?['message'] as String?);
    if (code == 401) {
      return PersonalProfileResult(
        success: false,
        requiresAuth: true,
        message: serverMsg ?? 'Please sign in to connect your personal information.',
      );
    }
    if (serverMsg != null && serverMsg.trim().isNotEmpty) {
      return PersonalProfileResult(success: false, message: serverMsg);
    }
    if (error.type == DioExceptionType.connectionTimeout ||
        error.type == DioExceptionType.receiveTimeout ||
        error.type == DioExceptionType.sendTimeout) {
      return PersonalProfileResult(
        success: false,
        message: 'Request to PHP backend (${ApiConfig.baseUrl}) timed out.',
      );
    }
    return PersonalProfileResult(success: false, message: fallback);
  }
}

final profileServiceProvider = Provider<ProfileService>((Ref ref) {
  return ProfileService(ref.watch(dioClientProvider));
});
