import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../api/chat_api_service.dart';

/// Outcome of executing an allowlisted NEO automation action.
class AutomationExecutionResult {
  const AutomationExecutionResult({
    required this.executed,
    required this.message,
    this.requiresManualLaunch = false,
    this.navigateRoute,
  });

  final bool executed;
  final String message;
  final bool requiresManualLaunch;
  final String? navigateRoute;
}

/// Executes allowlisted URL, search, maps, in-app navigation, dialer, SMS, reminder,
/// and webhook actions across Chrome Web and Android devices, syncing state to PHP/MySQL.
class AutomationService {
  AutomationService(this._chatApiService);

  final ChatApiService _chatApiService;

  Future<AutomationExecutionResult> executeAction(
    AgentActionModel action, {
    bool userApproved = false,
  }) async {
    if (action.requiresApproval && !userApproved) {
      return const AutomationExecutionResult(
        executed: false,
        message: 'Waiting for your approval before running this action.',
      );
    }

    switch (action.name) {
      case 'navigate_app':
        final dynamic rawRoute = action.payload['route'];
        final String? route =
            rawRoute is String && rawRoute.trim().isNotEmpty ? rawRoute.trim() : null;
        if (route == null) {
          return const AutomationExecutionResult(
            executed: false,
            message: 'Missing target screen route.',
          );
        }
        return AutomationExecutionResult(
          executed: true,
          navigateRoute: route,
          message: 'Opening ${action.title}...',
        );

      case 'create_reminder':
        return AutomationExecutionResult(
          executed: true,
          message: 'Reminder saved: ${action.subtitle}',
        );

      case 'list_reminders':
        return AutomationExecutionResult(
          executed: true,
          message: action.listedItems.isEmpty
              ? 'No saved reminders yet.'
              : 'Loaded ${action.listedItems.length} saved reminders.',
        );

      case 'trigger_webhook':
        if (action.id == null) {
          return const AutomationExecutionResult(
            executed: false,
            message: 'Database ID missing; cannot execute backend webhook.',
          );
        }
        final res = await _chatApiService.updateActionStatus(
          action.id!,
          approvalStatus: 'approved',
        );
        return AutomationExecutionResult(
          executed: res.success,
          message: res.message,
        );

      case 'open_youtube':
      case 'open_maps':
      case 'web_search':
      case 'open_url':
      case 'call_phone':
      case 'send_sms':
        final String? rawUrl = action.actionUrl;
        if (rawUrl == null || rawUrl.isEmpty) {
          return const AutomationExecutionResult(
            executed: false,
            message: 'No valid action URL was returned.',
          );
        }

        final Uri? uri = Uri.tryParse(rawUrl);
        if (uri == null || !_isAllowedScheme(uri.scheme)) {
          return const AutomationExecutionResult(
            executed: false,
            message: 'Blocked unsupported action URL scheme.',
          );
        }

        if (kIsWeb && (uri.scheme == 'tel' || uri.scheme == 'sms')) {
          return AutomationExecutionResult(
            executed: false,
            requiresManualLaunch: true,
            message:
                'Phone call/SMS actions run directly on Android phone (current browser preview: ${action.subtitle}).',
          );
        }

        bool launched = false;
        try {
          launched = await launchUrl(
            uri,
            mode: kIsWeb
                ? LaunchMode.platformDefault
                : LaunchMode.externalApplication,
            webOnlyWindowName: '_blank',
          );
        } catch (_) {
          launched = false;
        }

        if (action.id != null) {
          await _chatApiService.updateActionStatus(
            action.id!,
            approvalStatus: 'approved',
            executionStatus: launched ? 'succeeded' : 'failed',
          );
        }

        return AutomationExecutionResult(
          executed: launched,
          requiresManualLaunch: !launched,
          message: launched
              ? 'Opened ${action.title}.'
              : kIsWeb
                  ? 'Browser blocked auto-popup — tap Open below.'
                  : 'Could not open ${action.title} on this device.',
        );

      default:
        return AutomationExecutionResult(
          executed: false,
          message: 'Unsupported action type: ${action.name}',
        );
    }
  }

  Future<void> rejectAction(AgentActionModel action) async {
    if (action.id == null) {
      return;
    }
    await _chatApiService.updateActionStatus(
      action.id!,
      approvalStatus: 'rejected',
      executionStatus: 'cancelled',
    );
  }

  bool _isAllowedScheme(String scheme) {
    final String lower = scheme.toLowerCase();
    return lower == 'https' ||
        lower == 'http' ||
        lower == 'tel' ||
        lower == 'sms' ||
        lower == 'mailto';
  }
}

final automationServiceProvider = Provider<AutomationService>(
  (Ref ref) => AutomationService(ref.watch(chatApiServiceProvider)),
);
