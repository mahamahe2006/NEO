import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../services/api/api_config.dart';
import '../../../services/api/dio_client.dart';
import '../models/health_schedule.dart';

/// Authenticated REST sync client for PHP/MySQL `health_schedules` endpoints.
class HealthScheduleApiService {
  HealthScheduleApiService(this._dioClient);

  final DioClient _dioClient;

  Future<List<HealthSchedule>> fetchSchedules() async {
    final Response<dynamic> response = await _dioClient.client.get<dynamic>(
      ApiConfig.healthSchedulesPath,
    );
    final dynamic data = response.data;
    if (response.statusCode == 200 &&
        data is Map<String, dynamic> &&
        data['success'] == true &&
        data['schedules'] is List<dynamic>) {
      return (data['schedules'] as List<dynamic>)
          .whereType<Map<String, dynamic>>()
          .map(HealthSchedule.fromJson)
          .toList();
    }
    throw Exception('Failed to load remote health schedules.');
  }

  Future<HealthSchedule?> upsertSchedule(HealthSchedule schedule) async {
    final Map<String, dynamic> payload = schedule.toApiPayload();
    final Response<dynamic> response = schedule.serverId != null
        ? await _dioClient.client.patch<dynamic>(
            '${ApiConfig.healthSchedulesPath}/${schedule.serverId}',
            data: payload,
          )
        : await _dioClient.client.post<dynamic>(
            ApiConfig.healthSchedulesPath,
            data: payload,
          );
    final dynamic data = response.data;
    if ((response.statusCode == 200 || response.statusCode == 201) &&
        data is Map<String, dynamic> &&
        data['success'] == true &&
        data['schedule'] is Map<String, dynamic>) {
      return HealthSchedule.fromJson(
        data['schedule'] as Map<String, dynamic>,
      );
    }
    return null;
  }

  Future<HealthSchedule?> toggleSchedule(
    int serverId, {
    required bool enabled,
  }) async {
    final Response<dynamic> response = await _dioClient.client.patch<dynamic>(
      '${ApiConfig.healthSchedulesPath}/$serverId/toggle',
      data: <String, dynamic>{'enabled': enabled},
    );
    final dynamic data = response.data;
    if (response.statusCode == 200 &&
        data is Map<String, dynamic> &&
        data['success'] == true &&
        data['schedule'] is Map<String, dynamic>) {
      return HealthSchedule.fromJson(
        data['schedule'] as Map<String, dynamic>,
      );
    }
    return null;
  }

  Future<bool> deleteSchedule(int serverId) async {
    final Response<dynamic> response = await _dioClient.client.delete<dynamic>(
      '${ApiConfig.healthSchedulesPath}/$serverId',
    );
    return response.statusCode == 200;
  }
}

final healthScheduleApiServiceProvider = Provider<HealthScheduleApiService>(
  (Ref ref) => HealthScheduleApiService(ref.watch(dioClientProvider)),
);
