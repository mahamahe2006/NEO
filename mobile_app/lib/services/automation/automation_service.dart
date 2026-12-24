import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../features/health_schedule/providers/health_schedule_provider.dart';
import '../../features/health_schedule/services/health_schedule_intent_validator.dart';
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
    this.needsDisambiguation = false,
    this.requiresAuthentication = false,
    this.pendingContactSelection,
    this.navigateRoute,
  });

  final bool executed;
  final String message;
  final bool requiresManualLaunch;
  final bool requiresAccessibilitySetup;
  final bool needsDisambiguation;
  final bool requiresAuthentication;
  final PendingContactSelection? pendingContactSelection;
  final String? navigateRoute;
}

typedef HealthScheduleIntentExecutor = Future<AutomationExecutionResult> Function(
  AgentActionModel action,
  ValidatedScheduleIntent intent,
);

/// Executes allowlisted URL, search, maps, in-app navigation, dialer, contacts-based
/// Android calls, alarms, calendar reminders/meetings, Google Meet, cross-app Android
/// Accessibility automation, Smart Health Schedules, SMS, and webhook actions across
/// Chrome Web and Android devices, syncing state to PHP/MySQL.
class AutomationService {
  AutomationService(
    this._chatApiService,
    this._actionHandler,
    this._phoneAutomationService, {
    this.healthScheduleExecutor,
  });

  final ChatApiService _chatApiService;
  final NeoActionHandler _actionHandler;
  final PhoneAutomationService _phoneAutomationService;
  final HealthScheduleIntentExecutor? healthScheduleExecutor;

  /// Returns true when [actionName] requires an authenticated account
  /// (personal contacts, calls, calendar meetings, reminders, messaging, webhooks).
  static bool requiresAuthentication(String actionName) {
    final String normalized = actionName.trim().toLowerCase();
    if (normalized == 'phone_app_automation') {
      return true;
    }
    return const <String>{
      'call',
      'call_phone',
      'meeting',
      'calendar_event',
      'schedule_meeting',
      'create_reminder',
      'reminder',
      'list_reminders',
      'gmeet',
      'gmeet_schedule',
      'google_meet',
      'gmeet_whatsapp_share',
      'send_sms',
      'trigger_webhook',
    }.contains(normalized);
  }

  Future<AutomationExecutionResult> executeAction(
    AgentActionModel action, {
    bool userApproved = false,
    bool isAuthenticated = true,
  }) async {
    if (!isAuthenticated && requiresAuthentication(action.name)) {
      return const AutomationExecutionResult(
        executed: false,
        requiresAuthentication: true,
        message:
            'Sign in required: Please sign in or create an account to use calls, contacts, meetings, or personal reminders.',
      );
    }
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
        final String resolvedRoute = route == 'toggle_theme' &&
                (action.payload['theme'] ?? '').toString().trim().isNotEmpty
            ? 'toggle_theme_${action.payload['theme']}'
            : route;
        return AutomationExecutionResult(
          executed: true,
          navigateRoute: resolvedRoute,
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

      case 'gmeet':
      case 'google_meet':
        return _executeGoogleMeet(action);

      case 'gmeet_schedule':
        return _executeGoogleMeetSchedule(action);

      case 'gmeet_whatsapp_share':
        return _executeGoogleMeetAndShareWhatsApp(action);

      case 'alarm':
      case 'set_alarm':
        return _executeAlarmAction(action);

      case 'health_schedule':
        final ValidatedScheduleIntent? parsed =
            HealthScheduleIntentValidator.parseAndValidate(action.payload);
        if (parsed == null) {
          return const AutomationExecutionResult(
            executed: false,
            message:
                'Schedule parameters from AI could not be validated. Please configure it in Smart Schedule.',
          );
        }
        if (healthScheduleExecutor == null) {
          return const AutomationExecutionResult(
            executed: false,
            message: 'Smart Health Schedule service is unavailable here.',
          );
        }
        final AutomationExecutionResult healthOutcome =
            await healthScheduleExecutor!(action, parsed);
        if (action.id != null) {
          await _chatApiService.updateActionStatus(
            action.id!,
            approvalStatus: 'approved',
            executionStatus: healthOutcome.executed ? 'succeeded' : 'failed',
          );
        }
        return healthOutcome;

      case 'call':
      case 'call_phone':
      case 'meeting':
      case 'calendar_event':
      case 'schedule_meeting':
        final NeoActionResult deviceResult = await _executeDeviceMap(action);
        if (deviceResult.needsDisambiguation &&
            deviceResult.pendingSelection != null) {
          return AutomationExecutionResult(
            executed: false,
            needsDisambiguation: true,
            pendingContactSelection: deviceResult.pendingSelection!.copyWith(
              sourceActionId: action.id,
              sourceActionName: action.name,
            ),
            message: deviceResult.message,
          );
        }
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

      case 'open_phone_app':
        return _executeOpenPhoneApp(action);

      case 'share_contact_number':
        return _executeShareContactNumber(action);

      case 'screen_ui_action':
        return _executeScreenUiAction(action);

      case 'send_sms':
        if ((action.payload['channel'] ?? '').toString().toLowerCase() ==
            'whatsapp') {
          return _executeWhatsAppChat(action);
        }
        continue urlBranch;

      urlBranch:
      case 'open_youtube':
      case 'open_maps':
      case 'web_search':
      case 'open_url':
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

  /// Executes a pending call, meeting, Google Meet, or Meet+WhatsApp action
  /// after the user selects a specific [selected] contact candidate.
  Future<AutomationExecutionResult> executeSelectedContactAction(
    PendingContactSelection pending,
    NeoContactCandidate selected,
  ) async {
    if (pending.sourceActionName == 'gmeet_whatsapp_share') {
      final Map<String, dynamic> updatedPayload =
          Map<String, dynamic>.from(pending.originalPayload)
            ..['recipient'] = selected.displayName
            ..['phone'] = selected.phoneNumber ?? ''
            ..['_skip_contact_disambiguation'] = true;
      final AgentActionModel resolvedAction = AgentActionModel(
        id: pending.sourceActionId,
        name: 'gmeet_whatsapp_share',
        title: 'Share Meet on WhatsApp',
        subtitle: selected.displayName,
        payload: updatedPayload,
        requiresApproval: false,
        approvalStatus: 'approved',
        executionStatus: 'running',
      );
      return _executeGoogleMeetAndShareWhatsApp(resolvedAction);
    }

    final NeoActionResult outcome =
        await _actionHandler.executeWithSelectedContact(pending, selected);
    if (pending.sourceActionId != null) {
      await _chatApiService.updateActionStatus(
        pending.sourceActionId!,
        approvalStatus: 'approved',
        executionStatus: outcome.executed ? 'succeeded' : 'failed',
      );
    }
    return AutomationExecutionResult(
      executed: outcome.executed,
      requiresManualLaunch: outcome.requiresManualLaunch,
      message: outcome.message,
    );
  }

  Future<AutomationExecutionResult> _executeAlarmAction(
    AgentActionModel action,
  ) async {
    final NeoActionResult deviceResult = await _executeDeviceMap(action);
    if (deviceResult.executed &&
        _phoneAutomationService.isSupportedPlatform &&
        await _phoneAutomationService.isAccessibilityEnabled()) {
      // ColorOS Clock ignores SKIP_UI=true, so launch it with SKIP_UI=false,
      // confirm Save/Done if present, and return to NEO AI automatically.
      await _phoneAutomationService.runAutomation(
        packageName: '',
        steps: const <Map<String, dynamic>>[
          <String, dynamic>{'action': 'WAIT_MS', 'ms': 900},
          <String, dynamic>{
            'action': 'CLICK_TEXT',
            'target': 'Save',
            'optional': true,
          },
          <String, dynamic>{
            'action': 'CLICK_TEXT',
            'target': 'Done',
            'optional': true,
          },
          <String, dynamic>{'action': 'WAIT_MS', 'ms': 600},
          <String, dynamic>{
            'action': 'OPEN_APP',
            'package_name': 'com.example.neo_ai',
          },
        ],
      );
    }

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
  }

  Future<AutomationExecutionResult> _executeOpenPhoneApp(
    AgentActionModel action,
  ) async {
    final String targetApp =
        (action.payload['target_app'] ?? action.payload['target'] ?? action.title)
            .toString()
            .trim();
    final String packageName =
        (action.payload['package_name'] ?? '').toString().trim();
    final String contactQuery =
        (action.payload['query'] ?? '').toString().trim();

    if (_phoneAutomationService.isSupportedPlatform) {
      String? contactSummary;
      if (targetApp.toLowerCase().contains('contact') &&
          contactQuery.isNotEmpty) {
        final match = await _actionHandler.lookupContactNumber(contactQuery);
        if (match.phoneNumber != null && match.displayName != null) {
          contactSummary = '${match.displayName}: ${match.phoneNumber}';
        } else if (!match.granted && match.errorMessage != null) {
          contactSummary = match.errorMessage;
        }
      }

      final PhoneAutomationResult opened = await _phoneAutomationService.openApp(
        appName: targetApp,
        packageName: packageName,
      );
      if (opened.success) {
        if (action.id != null) {
          await _chatApiService.updateActionStatus(
            action.id!,
            approvalStatus: 'approved',
            executionStatus: 'succeeded',
          );
        }
        return AutomationExecutionResult(
          executed: true,
          message: contactSummary != null
              ? '$contactSummary (${opened.message})'
              : opened.message,
        );
      }
    }

    // Fallback to web URL if running in browser or app is not installed.
    final String? fallbackUrl = action.actionUrl;
    if (fallbackUrl != null && fallbackUrl.isNotEmpty) {
      final Uri? uri = Uri.tryParse(fallbackUrl);
      if (uri != null && _isAllowedScheme(uri.scheme)) {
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
              : 'Could not open ${action.title}.',
        );
      }
    }

    return AutomationExecutionResult(
      executed: false,
      message: _phoneAutomationService.isSupportedPlatform
          ? 'App "$targetApp" was not found on this phone.'
          : 'Opening phone apps runs on Android devices.',
    );
  }

  Future<AutomationExecutionResult> _executeGoogleMeet(
    AgentActionModel action,
  ) async {
    final bool hasExplicitUrl = action.payload['has_explicit_url'] == true;
    final bool createNew = action.payload['create_new'] == true;
    final String recipient =
        (action.payload['recipient'] ?? action.payload['attendee'] ?? '')
            .toString()
            .trim();

    if (recipient.isNotEmpty &&
        action.payload['_skip_contact_disambiguation'] != true) {
      final NeoContactLookupResult lookup = await _actionHandler.searchContacts(
        recipient,
        requireEmailOrPhone: true,
      );
      if (lookup.permissionGranted && lookup.matches.length > 1) {
        final String listLabel = lookup.matches
            .map((NeoContactCandidate c) => c.displayName)
            .join(', ');
        return AutomationExecutionResult(
          executed: false,
          needsDisambiguation: true,
          pendingContactSelection: PendingContactSelection(
            actionType: NeoDeviceActionType.gmeet,
            queryName: recipient,
            matches: lookup.matches,
            originalPayload: action.payload,
            sourceActionName: action.name,
            sourceActionId: action.id,
          ),
          message:
              'I found ${lookup.matches.length} contacts matching \'$recipient\': $listLabel. Which one would you like me to meet with?',
        );
      }
    }

    if (_phoneAutomationService.isSupportedPlatform) {
      if (hasExplicitUrl && action.actionUrl != null) {
        final Uri? uri = Uri.tryParse(action.actionUrl!);
        if (uri != null &&
            await launchUrl(uri, mode: LaunchMode.externalApplication)) {
          if (action.id != null) {
            await _chatApiService.updateActionStatus(
              action.id!,
              approvalStatus: 'approved',
              executionStatus: 'succeeded',
            );
          }
          return AutomationExecutionResult(
            executed: true,
            message: 'Opened Google Meet (${uri.toString()}).',
          );
        }
      }

      if (createNew && await _phoneAutomationService.isAccessibilityEnabled()) {
        final PhoneAutomationResult autoRes =
            await _phoneAutomationService.runAutomation(
          packageName: 'com.google.android.apps.tachyon',
          steps: const <Map<String, dynamic>>[
            <String, dynamic>{
              'action': 'OPEN_APP',
              'package_name': 'com.google.android.apps.tachyon',
            },
            <String, dynamic>{
              'action': 'CLICK_TEXT',
              'target': 'New',
              'optional': true,
            },
            <String, dynamic>{
              'action': 'CLICK_TEXT',
              'target': 'Create link',
            },
          ],
        );
        if (autoRes.success) {
          if (action.id != null) {
            await _chatApiService.updateActionStatus(
              action.id!,
              approvalStatus: 'approved',
              executionStatus: 'succeeded',
            );
          }
          return AutomationExecutionResult(
            executed: true,
            message: 'Opened Google Meet and started a new meeting.',
          );
        }
      }

      final PhoneAutomationResult openedMeet =
          await _phoneAutomationService.openApp(
        appName: 'Meet',
        packageName: 'com.google.android.apps.tachyon',
      );
      if (openedMeet.success) {
        if (action.id != null) {
          await _chatApiService.updateActionStatus(
            action.id!,
            approvalStatus: 'approved',
            executionStatus: 'succeeded',
          );
        }
        return AutomationExecutionResult(
          executed: true,
          message: 'Opened Google Meet app.',
        );
      }
    }

    final NeoActionResult fallback = await _executeDeviceMap(action);
    return AutomationExecutionResult(
      executed: fallback.executed,
      requiresManualLaunch: fallback.requiresManualLaunch,
      message: fallback.message,
    );
  }

  Future<AutomationExecutionResult> _executeGoogleMeetSchedule(
    AgentActionModel action,
  ) async {
    final Map<String, String> fields = action.automationFields;
    final ({int startMs, int endMs}) window = _parseCalendarWindow(fields);
    final String description = (fields['description'] ?? '').trim().isNotEmpty
        ? fields['description']!.trim()
        : (fields['notes'] ?? '').trim();
    final String eventTitle = (fields['title'] ?? '').trim().isNotEmpty
        ? fields['title']!.trim()
        : (description.isNotEmpty ? 'Google Meet: $description' : 'Google Meet');
    final String calendarNotes = description.isNotEmpty
        ? '$description\n\nGoogle Meet: https://meet.google.com/new'
        : 'Google Meet: https://meet.google.com/new';
    final String whenLabel = [
      if ((fields['date'] ?? '').trim().isNotEmpty) fields['date']!.trim(),
      if ((fields['time'] ?? '').trim().isNotEmpty) fields['time']!.trim(),
    ].join(' ');

    if (_phoneAutomationService.isSupportedPlatform) {
      final bool opened = await _phoneAutomationService.openCalendarEvent(
        title: eventTitle,
        description: calendarNotes,
        beginTimeMs: window.startMs,
        endTimeMs: window.endMs,
      );
      if (opened) {
        if (action.id != null) {
          await _chatApiService.updateActionStatus(
            action.id!,
            approvalStatus: 'approved',
            executionStatus: 'succeeded',
          );
        }
        final String summaryWhen = whenLabel.isNotEmpty ? ' for $whenLabel' : '';
        return AutomationExecutionResult(
          executed: true,
          message:
              'Opened Calendar to schedule "$eventTitle"$summaryWhen with description "$description".',
        );
      }
    }

    // Web/desktop fallback: pre-fill Google Calendar template URL cleanly.
    final DateTime startUtc =
        DateTime.fromMillisecondsSinceEpoch(window.startMs).toUtc();
    final DateTime endUtc =
        DateTime.fromMillisecondsSinceEpoch(window.endMs).toUtc();
    String twoDigits(int n) => n.toString().padLeft(2, '0');
    String gcalTimestamp(DateTime dt) =>
        '${dt.year}${twoDigits(dt.month)}${twoDigits(dt.day)}T'
        '${twoDigits(dt.hour)}${twoDigits(dt.minute)}${twoDigits(dt.second)}Z';

    final Uri gcalUri = Uri.https('calendar.google.com', '/calendar/render', <String, String>{
      'action': 'TEMPLATE',
      'text': eventTitle,
      'details': calendarNotes,
      'dates': '${gcalTimestamp(startUtc)}/${gcalTimestamp(endUtc)}',
    });
    final bool launched = await launchUrl(
      gcalUri,
      mode: LaunchMode.platformDefault,
      webOnlyWindowName: '_blank',
    );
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
          ? 'Opened Google Calendar to schedule "$eventTitle" ($whenLabel).'
          : 'Unable to open Calendar automatically.',
    );
  }

  Future<AutomationExecutionResult> _executeGoogleMeetAndShareWhatsApp(
    AgentActionModel action,
  ) async {
    final String rawRecipient =
        (action.payload['recipient'] ?? '').toString().trim();
    final String recipient =
        rawRecipient.toLowerCase() == 'whatsapp' ? '' : rawRecipient;
    final String prefix =
        (action.payload['message_prefix'] ?? 'Join my Google Meet: ')
            .toString();

    if (recipient.isNotEmpty &&
        action.payload['_skip_contact_disambiguation'] != true) {
      final NeoContactLookupResult lookup = await _actionHandler.searchContacts(
        recipient,
      );
      if (lookup.permissionGranted && lookup.matches.length > 1) {
        final String listLabel = lookup.matches
            .map((NeoContactCandidate c) => c.displayName)
            .join(', ');
        return AutomationExecutionResult(
          executed: false,
          needsDisambiguation: true,
          pendingContactSelection: PendingContactSelection(
            actionType: NeoDeviceActionType.gmeet,
            queryName: recipient,
            matches: lookup.matches,
            originalPayload: action.payload,
            sourceActionName: 'gmeet_whatsapp_share',
            sourceActionId: action.id,
          ),
          message:
              'I found ${lookup.matches.length} contacts matching \'$recipient\': $listLabel. Which one would you like me to invite on Google Meet?',
        );
      }
    }

    if (!_phoneAutomationService.isSupportedPlatform) {
      return const AutomationExecutionResult(
        executed: false,
        message: 'Google Meet + WhatsApp automation runs on Android devices.',
      );
    }

    if (!await _phoneAutomationService.isAccessibilityEnabled()) {
      return const AutomationExecutionResult(
        executed: false,
        requiresAccessibilitySetup: true,
        message:
            'NEO AI Accessibility Service is disabled. Enable it in Settings, then tap Approve & Run.',
      );
    }

    final List<Map<String, dynamic>> steps = <Map<String, dynamic>>[
      <String, dynamic>{
        'action': 'OPEN_APP',
        'package_name': 'com.google.android.apps.tachyon',
      },
      <String, dynamic>{
        'action': 'CLICK_TEXT',
        'target': 'New',
        'optional': true,
      },
      <String, dynamic>{'action': 'CLICK_TEXT', 'target': 'Create link'},
      <String, dynamic>{'action': 'WAIT_MS', 'ms': 900},
      <String, dynamic>{'action': 'CAPTURE_MEET_LINK'},
      <String, dynamic>{
        'action': 'OPEN_APP',
        'package_name': 'com.whatsapp',
      },
      if (recipient.isNotEmpty) ...<Map<String, dynamic>>[
        <String, dynamic>{'action': 'CLICK_TEXT', 'target': 'Search'},
        <String, dynamic>{
          'action': 'INPUT_TEXT',
          'label': 'Search',
          'value': recipient,
        },
        <String, dynamic>{'action': 'WAIT_MS', 'ms': 900},
        <String, dynamic>{'action': 'CLICK_TEXT', 'target': recipient},
        <String, dynamic>{'action': 'WAIT_MS', 'ms': 600},
        <String, dynamic>{
          'action': 'INPUT_TEXT',
          'label': 'Message',
          'value': '$prefix{captured}',
        },
        <String, dynamic>{'action': 'CLICK_TEXT', 'target': 'Send'},
      ],
    ];

    final PhoneAutomationResult outcome =
        await _phoneAutomationService.runAutomation(
      packageName: 'com.google.android.apps.tachyon',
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
      message: outcome.success
          ? (recipient.isNotEmpty
              ? 'Created Google Meet link and sent it to "$recipient" on WhatsApp.'
              : 'Created & copied Google Meet link! Pick a WhatsApp group and paste to send.')
          : outcome.message,
    );
  }

  Future<AutomationExecutionResult> _executeWhatsAppChat(
    AgentActionModel action,
  ) async {
    final String rawRecipient =
        (action.payload['recipient'] ?? '').toString().trim();
    final String recipient = rawRecipient.isEmpty
        ? ''
        : NeoActionHandler.cleanDisplayName(rawRecipient);
    final String text = (action.payload['message'] ?? '').toString().trim();

    if (_phoneAutomationService.isSupportedPlatform) {
      final bool accessibilityOn =
          await _phoneAutomationService.isAccessibilityEnabled();
      String resolvedName = recipient;
      String digitsOnly = recipient.replaceAll(RegExp(r'\D'), '');

      if (recipient.isNotEmpty) {
        final match = await _actionHandler.lookupContactNumber(recipient);
        if (match.phoneNumber != null) {
          resolvedName = match.displayName ?? recipient;
          digitsOnly = match.phoneNumber!.replaceAll(RegExp(r'\D'), '');
        }
      }

      if (digitsOnly.length == 10 &&
          RegExp(r'^[6-9]\d{9}$').hasMatch(digitsOnly)) {
        digitsOnly = '91$digitsOnly';
      }

      if (digitsOnly.isNotEmpty) {
        final Uri waUri = Uri.parse(
          'https://wa.me/$digitsOnly${text.isNotEmpty ? '?text=${Uri.encodeComponent(text)}' : ''}',
        );
        bool launched = false;
        try {
          launched = await launchUrl(
            waUri,
            mode: LaunchMode.externalApplication,
          );
        } catch (_) {
          launched = false;
        }
        if (launched) {
          bool sentTapped = false;
          if (text.isNotEmpty && accessibilityOn) {
            // Auto-tap WhatsApp's Send button once wa.me opens the chat composer.
            final PhoneAutomationResult sendRes =
                await _phoneAutomationService.runAutomation(
              packageName: '',
              steps: const <Map<String, dynamic>>[
                <String, dynamic>{'action': 'WAIT_MS', 'ms': 2200},
                <String, dynamic>{'action': 'CLICK_TEXT', 'target': 'Send'},
              ],
            );
            sentTapped = sendRes.success;
          }
          if (action.id != null) {
            await _chatApiService.updateActionStatus(
              action.id!,
              approvalStatus: 'approved',
              executionStatus: 'succeeded',
            );
          }
          return AutomationExecutionResult(
            executed: true,
            message: text.isNotEmpty
                ? (sentTapped
                    ? 'Sent WhatsApp message to $resolvedName.'
                    : (accessibilityOn
                        ? 'Opened WhatsApp chat with $resolvedName (message filled — tap Send if not already sent).'
                        : 'Opened WhatsApp chat with $resolvedName. Turn on NEO AI Accessibility in Settings to auto-tap Send.'))
                : 'Opened WhatsApp chat for $resolvedName.',
          );
        }
      }

      // If recipient is a WhatsApp group or unmatched contact name, search & send in-app via Accessibility.
      if (recipient.isNotEmpty && accessibilityOn) {
        final List<Map<String, dynamic>> steps = <Map<String, dynamic>>[
          <String, dynamic>{
            'action': 'OPEN_APP',
            'package_name': 'com.whatsapp',
          },
          <String, dynamic>{'action': 'WAIT_MS', 'ms': 500},
          <String, dynamic>{'action': 'CLICK_TEXT', 'target': 'Search'},
          <String, dynamic>{'action': 'WAIT_MS', 'ms': 450},
          <String, dynamic>{
            'action': 'INPUT_TEXT',
            'label': 'Search',
            'value': recipient,
          },
          <String, dynamic>{'action': 'WAIT_MS', 'ms': 1100},
          <String, dynamic>{'action': 'CLICK_TEXT', 'target': recipient},
          if (text.isNotEmpty) <String, dynamic>{'action': 'WAIT_MS', 'ms': 650},
          if (text.isNotEmpty)
            <String, dynamic>{
              'action': 'INPUT_TEXT',
              'label': 'Message',
              'value': text,
            },
          if (text.isNotEmpty) <String, dynamic>{'action': 'WAIT_MS', 'ms': 450},
          if (text.isNotEmpty)
            <String, dynamic>{'action': 'CLICK_TEXT', 'target': 'Send'},
        ];
        final PhoneAutomationResult stepRes =
            await _phoneAutomationService.runAutomation(
          packageName: 'com.whatsapp',
          steps: steps,
        );
        if (stepRes.success) {
          if (action.id != null) {
            await _chatApiService.updateActionStatus(
              action.id!,
              approvalStatus: 'approved',
              executionStatus: 'succeeded',
            );
          }
          return AutomationExecutionResult(
            executed: true,
            message: text.isNotEmpty
                ? 'Sent WhatsApp message to "$recipient".'
                : 'Opened WhatsApp chat for "$recipient".',
          );
        }
      }

      final PhoneAutomationResult fallbackOpen =
          await _phoneAutomationService.openApp(
        appName: 'WhatsApp',
        packageName: 'com.whatsapp',
      );
      return AutomationExecutionResult(
        executed: fallbackOpen.success,
        message: fallbackOpen.success
            ? 'Opened WhatsApp (contact "$recipient" was not found with a number).'
            : fallbackOpen.message,
      );
    }

    // Web preview fallback
    final Uri fallbackUri = Uri.parse(
      action.actionUrl ?? 'https://web.whatsapp.com',
    );
    final bool webLaunched = await launchUrl(
      fallbackUri,
      mode: LaunchMode.platformDefault,
      webOnlyWindowName: '_blank',
    );
    return AutomationExecutionResult(
      executed: webLaunched,
      requiresManualLaunch: !webLaunched,
      message: webLaunched
          ? 'Opened WhatsApp Web.'
          : 'Could not open WhatsApp Web.',
    );
  }

  ({int startMs, int endMs}) _parseCalendarWindow(Map<String, String> fields) {
    final DateTime now = DateTime.now();
    DateTime baseDate = DateTime(now.year, now.month, now.day);
    final String dateText = (fields['date'] ?? '').trim().toLowerCase();
    if (dateText.contains('day after tomorrow')) {
      baseDate = baseDate.add(const Duration(days: 2));
    } else if (dateText.contains('tomorrow') || dateText.contains('naalaiku')) {
      baseDate = baseDate.add(const Duration(days: 1));
    } else {
      const Map<String, int> weekdays = <String, int>{
        'monday': DateTime.monday,
        'tuesday': DateTime.tuesday,
        'wednesday': DateTime.wednesday,
        'thursday': DateTime.thursday,
        'friday': DateTime.friday,
        'saturday': DateTime.saturday,
        'sunday': DateTime.sunday,
      };
      bool matchedWeekday = false;
      for (final MapEntry<String, int> entry in weekdays.entries) {
        if (dateText.contains(entry.key)) {
          int delta = (entry.value - baseDate.weekday + 7) % 7;
          if (delta == 0) delta = 7;
          baseDate = baseDate.add(Duration(days: delta));
          matchedWeekday = true;
          break;
        }
      }
      if (!matchedWeekday) {
        final RegExpMatch? isoMatch =
            RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(dateText);
        final RegExpMatch? dmyMatch =
            RegExp(r'^(\d{1,2})[/-](\d{1,2})(?:[/-](\d{2,4}))?$')
                .firstMatch(dateText);
        if (isoMatch != null) {
          final int y = int.parse(isoMatch.group(1)!);
          final int m = int.parse(isoMatch.group(2)!);
          final int d = int.parse(isoMatch.group(3)!);
          baseDate = DateTime(y, m, d);
        } else if (dmyMatch != null) {
          final int d = int.parse(dmyMatch.group(1)!);
          final int m = int.parse(dmyMatch.group(2)!);
          int y = int.tryParse(dmyMatch.group(3) ?? '') ?? now.year;
          if (y < 100) y += 2000;
          baseDate = DateTime(y, m, d);
        }
      }
    }

    int hour = 10;
    int minute = 0;
    final String timeText = (fields['time'] ?? '').trim();
    final RegExpMatch? timeMatch = RegExp(
      r'(\d{1,2})(?::(\d{2}))?\s*(am|pm)?',
      caseSensitive: false,
    ).firstMatch(timeText);
    if (timeMatch != null) {
      int parsedHour = int.tryParse(timeMatch.group(1) ?? '') ?? 10;
      minute = int.tryParse(timeMatch.group(2) ?? '') ?? 0;
      final String meridiem = (timeMatch.group(3) ?? '').toLowerCase();
      if (meridiem == 'pm' && parsedHour < 12) {
        parsedHour += 12;
      } else if (meridiem == 'am' && parsedHour == 12) {
        parsedHour = 0;
      }
      hour = parsedHour.clamp(0, 23);
      minute = minute.clamp(0, 59);
    }

    final DateTime start = DateTime(
      baseDate.year,
      baseDate.month,
      baseDate.day,
      hour,
      minute,
    );
    final DateTime end = start.add(const Duration(hours: 1));
    return (
      startMs: start.millisecondsSinceEpoch,
      endMs: end.millisecondsSinceEpoch,
    );
  }

  Future<AutomationExecutionResult> _executeShareContactNumber(
    AgentActionModel action,
  ) async {
    final String rawSource =
        (action.payload['source_contact'] ?? '').toString().trim();
    final String recipient =
        (action.payload['recipient'] ?? '').toString().trim();
    final String channel =
        (action.payload['channel'] ?? 'whatsapp').toString().toLowerCase();

    if (rawSource.isEmpty || recipient.isEmpty) {
      return const AutomationExecutionResult(
        executed: false,
        message: 'Missing source contact or recipient.',
      );
    }

    final match = await _actionHandler.lookupContactNumber(rawSource);
    if (!match.granted) {
      return AutomationExecutionResult(
        executed: false,
        message: match.errorMessage ?? 'Contacts permission is required.',
      );
    }
    if (match.phoneNumber == null || match.phoneNumber!.trim().isEmpty) {
      return AutomationExecutionResult(
        executed: false,
        message:
            match.errorMessage ?? 'Could not find a phone number for "$rawSource".',
      );
    }

    final String sourceName = (match.displayName ?? rawSource).trim();
    final String phoneNumber = match.phoneNumber!.trim();
    final String shareText = '$sourceName: $phoneNumber';

    try {
      await Clipboard.setData(ClipboardData(text: shareText));
    } catch (_) {}

    if (channel == 'sms') {
      final recMatch = await _actionHandler.lookupContactNumber(recipient);
      final String targetDigits = recMatch.phoneNumber ?? recipient;
      final Uri smsUri = Uri.parse(
        'sms:$targetDigits?body=${Uri.encodeComponent(shareText)}',
      );
      final bool launched = await launchUrl(
        smsUri,
        mode: LaunchMode.externalApplication,
      );
      return AutomationExecutionResult(
        executed: launched,
        message: launched
            ? 'Copied $sourceName ($phoneNumber) and opened SMS to $recipient.'
            : 'Copied $sourceName ($phoneNumber), could not open SMS.',
      );
    }

    final AgentActionModel waAction = AgentActionModel(
      id: action.id,
      name: 'send_sms',
      title: 'WhatsApp Auto-Send',
      subtitle: 'To $recipient: $shareText',
      payload: <String, dynamic>{
        'recipient': recipient,
        'message': shareText,
        'channel': 'whatsapp',
        'auto_send': true,
      },
      requiresApproval: false,
      approvalStatus: 'approved',
      executionStatus: 'queued',
    );
    return _executeWhatsAppChat(waAction);
  }

  Future<AutomationExecutionResult> _executeScreenUiAction(
    AgentActionModel action,
  ) async {
    if (!_phoneAutomationService.isSupportedPlatform) {
      return const AutomationExecutionResult(
        executed: false,
        message: 'Screen UI automation runs on Android devices.',
      );
    }
    final bool enabled = await _phoneAutomationService.isAccessibilityEnabled();
    if (!enabled) {
      return const AutomationExecutionResult(
        executed: false,
        requiresAccessibilitySetup: true,
        message:
            'NEO AI Accessibility Service is disabled. Enable it in Settings to automate across screens.',
      );
    }

    final List<Map<String, dynamic>> steps = action.automationSteps;
    if (steps.isEmpty) {
      return const AutomationExecutionResult(
        executed: false,
        message: 'No screen automation steps provided.',
      );
    }

    final PhoneAutomationResult res = await _phoneAutomationService.runAutomation(
      packageName: '',
      steps: steps,
    );
    if (action.id != null) {
      await _chatApiService.updateActionStatus(
        action.id!,
        approvalStatus: 'approved',
        executionStatus: res.success ? 'succeeded' : 'failed',
      );
    }
    return AutomationExecutionResult(
      executed: res.success,
      requiresAccessibilitySetup: res.needsAccessibility,
      message: res.success ? '${action.title} completed.' : res.message,
    );
  }

  Future<AutomationExecutionResult> _executePhoneAppAutomation(
    AgentActionModel action,
  ) async {
    if (!_phoneAutomationService.isSupportedPlatform) {
      return const AutomationExecutionResult(
        executed: false,
        message: 'Phone app automation runs on Android devices with Accessibility enabled.',
      );
    }

    final Map<String, String> fields = action.automationFields;
    final String targetLower = action.targetApp.trim().toLowerCase();
    if (targetLower.contains('calendar') && fields.isNotEmpty) {
      final ({int startMs, int endMs}) window = _parseCalendarWindow(fields);
      final String eventTitle = (fields['title'] ?? '').trim().isNotEmpty
          ? fields['title']!.trim()
          : (action.subtitle.isNotEmpty ? action.subtitle : 'NEO AI Event');
      final String eventNotes = (fields['notes'] ?? '').trim();

      final bool inserted = await _phoneAutomationService.openCalendarEvent(
        title: eventTitle,
        description: eventNotes,
        beginTimeMs: window.startMs,
        endTimeMs: window.endMs,
      );
      if (inserted) {
        if (action.id != null) {
          await _chatApiService.updateActionStatus(
            action.id!,
            approvalStatus: 'approved',
            executionStatus: 'succeeded',
          );
        }
        return AutomationExecutionResult(
          executed: true,
          message: 'Opened Calendar with "$eventTitle" pre-filled.',
        );
      }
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
      appName: action.targetApp,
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
    healthScheduleExecutor: (
      AgentActionModel _,
      ValidatedScheduleIntent intent,
    ) async {
      final HealthScheduleNotifier notifier =
          ref.read(healthScheduleProvider.notifier);
      bool lockConfirmed = false;
      if (intent.requestsScreenLock) {
        await notifier.refreshDiagnosticsAndReschedule();
        final bool isActive =
            ref.read(healthScheduleProvider).diagnostics.isDeviceAdminActive;
        lockConfirmed = isActive
            ? true
            : await notifier.requestDeviceAdminActivation();
      }
      final ({bool applied, String message}) outcome =
          await notifier.applyValidatedIntent(
        intent,
        userConfirmedLock: lockConfirmed,
      );
      return AutomationExecutionResult(
        executed: outcome.applied,
        message: outcome.message,
      );
    },
  ),
);
