import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../api/chat_api_service.dart';
import '../neo_action_handler.dart';
import 'phone_automation_service.dart';

/// Outcome of executing an allowlisted NEO automation action.
class AutomationExecutionResult {
  const AutomationExecutionResult({
    required this.executed,
    required this.message,
    this.requiresManualLaunch = false,
    this.requiresAccessibilitySetup = false,
    this.navigateRoute,
  });

  final bool executed;
  final String message;
  final bool requiresManualLaunch;
  final bool requiresAccessibilitySetup;
  final String? navigateRoute;
}

/// Executes allowlisted URL, search, maps, in-app navigation, dialer, contacts-based
/// Android calls, alarms, calendar reminders/meetings, Google Meet, cross-app Android
/// Accessibility automation, SMS, and webhook actions across Chrome Web and Android devices,
/// syncing state to PHP/MySQL.
class AutomationService {
  AutomationService(
    this._chatApiService,
    this._actionHandler,
    this._phoneAutomationService,
  );

  final ChatApiService _chatApiService;
  final NeoActionHandler _actionHandler;
  final PhoneAutomationService _phoneAutomationService;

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

    final String normalizedName = action.name.toUpperCase();
    if (normalizedName == 'PHONE_APP_AUTOMATION') {
      return _executePhoneAppAutomation(action);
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
      case 'reminder':
        final bool hasScheduleFields = action.payload.containsKey('time') ||
            action.payload.containsKey('date') ||
            action.payload.containsKey('start_time');
        if (hasScheduleFields &&
            !kIsWeb &&
            defaultTargetPlatform == TargetPlatform.android) {
          final NeoActionResult calRes =
              await _executeDeviceMap(action, overrideAction: 'reminder');
          return AutomationExecutionResult(
            executed: calRes.executed,
            requiresManualLaunch: calRes.requiresManualLaunch,
            message: calRes.executed
                ? 'Reminder saved & opened in Calendar: ${action.subtitle}'
                : 'Reminder saved: ${action.subtitle}. (${calRes.message})',
          );
        }
        return AutomationExecutionResult(
          executed: true,
          message: 'Reminder saved: ${action.subtitle}',
        );

      case 'call':
      case 'call_phone':
      case 'alarm':
      case 'set_alarm':
      case 'meeting':
      case 'calendar_event':
      case 'schedule_meeting':
      case 'gmeet':
      case 'google_meet':
        final NeoActionResult deviceResult = await _executeDeviceMap(action);
        if (action.id != null) {
          await _chatApiService.updateActionStatus(
            action.id!,
            approvalStatus: 'approved',
            executionStatus: deviceResult.executed ? 'succeeded' : 'failed',
          );
        }
        return AutomationExecutionResult(
          executed: deviceResult.executed,
          requiresManualLaunch: deviceResult.requiresManualLaunch,
          message: deviceResult.message,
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

  Future<NeoActionResult> _executeDeviceMap(
    AgentActionModel action, {
    String? overrideAction,
  }) {
    final Map<String, dynamic> map = <String, dynamic>{
      'action': overrideAction ?? action.name,
      'title': action.title,
      'subtitle': action.subtitle,
      ...action.payload,
    };
    return _actionHandler.executeActionMap(map);
  }

  /// Directly executes a raw structured JSON device action from any AI model.
  Future<NeoActionResult> executeRawModelAction(String rawJson) =>
      _actionHandler.executeFromRaw(rawJson);

  Future<AutomationExecutionResult> _executePhoneAppAutomation(
    AgentActionModel action,
  ) async {
    if (!_phoneAutomationService.isSupportedPlatform) {
      return const AutomationExecutionResult(
        executed: false,
        message: 'Phone app automation runs on Android devices with Accessibility enabled.',
      );
    }

    final bool enabled = await _phoneAutomationService.isAccessibilityEnabled();
    if (!enabled) {
      return const AutomationExecutionResult(
        executed: false,
        requiresAccessibilitySetup: true,
        message:
            'NEO AI Accessibility Service is disabled. Enable it in Settings, then tap Approve & Run.',
      );
    }

    final String packageName = _phoneAutomationService.resolveAndroidPackage(
      action.targetApp,
      explicitPackage: action.packageName,
    );
    final List<Map<String, dynamic>> steps = action.automationSteps.isNotEmpty
        ? action.automationSteps
        : _phoneAutomationService.buildFallbackSteps(
            targetApp: action.targetApp,
            packageName: packageName,
            fields: action.payload['fields'] is Map
                ? (action.payload['fields'] as Map).map(
                    (dynamic k, dynamic v) =>
                        MapEntry<String, dynamic>(k.toString(), v),
                  )
                : const <String, dynamic>{},
          );

    final PhoneAutomationResult outcome =
        await _phoneAutomationService.runAutomation(
      packageName: packageName,
      steps: steps,
    );

    if (action.id != null) {
      await _chatApiService.updateActionStatus(
        action.id!,
        approvalStatus: 'approved',
        executionStatus: outcome.success ? 'succeeded' : 'failed',
      );
    }

    return AutomationExecutionResult(
      executed: outcome.success,
      requiresAccessibilitySetup: outcome.needsAccessibility,
      message: outcome.message,
    );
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
  (Ref ref) => AutomationService(
    ref.watch(chatApiServiceProvider),
    ref.watch(neoActionHandlerProvider),
    ref.watch(phoneAutomationServiceProvider),
  ),
);
