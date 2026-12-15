import 'dart:convert';

import 'package:android_intent_plus/android_intent.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_contacts/flutter_contacts.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:url_launcher/url_launcher.dart';

import 'neo_permission_manager.dart';

/// Supported device automation commands parsed from AI model JSON outputs.
enum NeoDeviceActionType {
  call,
  alarm,
  reminder,
  meeting,
  gmeet,
}

/// Callback signature for launching an Android Intent cleanly (injectable for tests).
typedef AndroidIntentLauncher = Future<bool> Function({
  required String action,
  String? data,
  String? type,
  Map<String, dynamic>? arguments,
});

/// Callback signature for loading device contacts cleanly (injectable for tests).
typedef ContactsLoader = Future<List<Contact>> Function();

/// Callback signature for launching an external URI cleanly (injectable for tests).
typedef ExternalUriLauncher = Future<bool> Function(Uri uri);

/// Result returned by [NeoActionHandler] after running or safely falling back.
class NeoActionResult {
  const NeoActionResult({
    required this.executed,
    required this.message,
    this.actionType,
    this.fallbackUsed = false,
    this.permissionDenied = false,
    this.requiresAppSettings = false,
    this.requiresManualLaunch = false,
    this.resolvedTarget,
  });

  final bool executed;
  final String message;
  final NeoDeviceActionType? actionType;
  final bool fallbackUsed;
  final bool permissionDenied;
  final bool requiresAppSettings;
  final bool requiresManualLaunch;
  final String? resolvedTarget;
}

/// Model-agnostic Android device automation handler for structured AI JSON outputs:
/// supports `call`, `alarm`, `reminder`, `meeting`, and `gmeet` across any LLM or backend,
/// searches on-device Contacts by name, and degrades gracefully when permissions are denied.
class NeoActionHandler {
  NeoActionHandler(
    this._permissionManager, {
    AndroidIntentLauncher? intentLauncher,
    ContactsLoader? contactsLoader,
    ExternalUriLauncher? uriLauncher,
    this.overrideAndroidPlatform,
  })  : _intentLauncher = intentLauncher ?? _defaultIntentLauncher,
        _contactsLoader = contactsLoader ?? _defaultContactsLoader,
        _uriLauncher = uriLauncher ?? _defaultUriLauncher;

  final NeoPermissionManager _permissionManager;
  final AndroidIntentLauncher _intentLauncher;
  final ContactsLoader _contactsLoader;
  final ExternalUriLauncher _uriLauncher;
  final bool? overrideAndroidPlatform;

  bool get _isAndroid {
    if (overrideAndroidPlatform != null) {
      return overrideAndroidPlatform!;
    }
    return !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
  }

  static Future<bool> _defaultIntentLauncher({
    required String action,
    String? data,
    String? type,
    Map<String, dynamic>? arguments,
  }) async {
    try {
      final AndroidIntent intent = AndroidIntent(
        action: action,
        data: data,
        type: type,
        arguments: arguments,
      );
      final bool? canResolve = await intent.canResolveActivity();
      if (canResolve == false) {
        return false;
      }
      await intent.launch();
      return true;
    } catch (_) {
      return false;
    }
  }

  static Future<List<Contact>> _defaultContactsLoader() =>
      FlutterContacts.getContacts(withProperties: true);

  static Future<bool> _defaultUriLauncher(Uri uri) async {
    try {
      return await launchUrl(
        uri,
        mode: kIsWeb
            ? LaunchMode.platformDefault
            : LaunchMode.externalApplication,
        webOnlyWindowName: '_blank',
      );
    } catch (_) {
      return false;
    }
  }

  /// Extracts a JSON action map from raw model text (supports plain JSON,
  /// markdown code fences, or `[[ACTION:{...}]]` inline tags from any LLM).
  Map<String, dynamic>? parseActionJson(String rawOutput) {
    final String trimmed = rawOutput.trim();
    if (trimmed.isEmpty) {
      return null;
    }

    final RegExp tagPattern = RegExp(
      r'\[\[ACTION:\s*(\{.*?\})\s*\]\]',
      caseSensitive: false,
      dotAll: true,
    );
    final RegExpMatch? tagMatch = tagPattern.firstMatch(trimmed);
    String candidate = tagMatch != null ? (tagMatch.group(1) ?? '') : trimmed;

    final RegExp fencePattern = RegExp(
      r'```(?:json)?\s*(\{.*?\})\s*```',
      caseSensitive: false,
      dotAll: true,
    );
    final RegExpMatch? fenceMatch = fencePattern.firstMatch(candidate);
    if (fenceMatch != null) {
      candidate = fenceMatch.group(1) ?? candidate;
    }

    final Map<String, dynamic>? direct = _tryDecodeMap(candidate);
    if (direct != null) {
      return direct;
    }

    final int firstBrace = candidate.indexOf('{');
    final int lastBrace = candidate.lastIndexOf('}');
    if (firstBrace >= 0 && lastBrace > firstBrace) {
      return _tryDecodeMap(candidate.substring(firstBrace, lastBrace + 1));
    }
    return null;
  }

  Map<String, dynamic>? _tryDecodeMap(String text) {
    try {
      final dynamic decoded = jsonDecode(text);
      if (decoded is Map) {
        return decoded.map(
          (dynamic k, dynamic v) => MapEntry<String, dynamic>(k.toString(), v),
        );
      }
    } catch (_) {
      return null;
    }
    return null;
  }

  /// Resolves a generic action name from any model/backend schema into [NeoDeviceActionType].
  NeoDeviceActionType? resolveActionType(String? rawAction) {
    final String key = (rawAction ?? '').trim().toLowerCase();
    switch (key) {
      case 'call':
      case 'call_phone':
      case 'phone_call':
      case 'dial':
        return NeoDeviceActionType.call;
      case 'alarm':
      case 'set_alarm':
      case 'create_alarm':
        return NeoDeviceActionType.alarm;
      case 'reminder':
      case 'create_reminder':
      case 'add_reminder':
        return NeoDeviceActionType.reminder;
      case 'meeting':
      case 'calendar':
      case 'calendar_event':
      case 'create_meeting':
      case 'schedule_meeting':
        return NeoDeviceActionType.meeting;
      case 'gmeet':
      case 'google_meet':
      case 'meet':
      case 'join_meet':
      case 'video_meeting':
        return NeoDeviceActionType.gmeet;
      default:
        return null;
    }
  }

  /// Parses raw JSON output from any AI model and executes the matching device action.
  Future<NeoActionResult> executeFromRaw(String rawModelOutput) async {
    final Map<String, dynamic>? parsed = parseActionJson(rawModelOutput);
    if (parsed == null) {
      return const NeoActionResult(
        executed: false,
        message: 'No valid JSON device action found in AI response.',
      );
    }
    return executeActionMap(parsed);
  }

  /// Executes a normalized JSON action map (`action`/`name`/`type` + fields/payload).
  Future<NeoActionResult> executeActionMap(Map<String, dynamic> json) async {
    final Map<String, dynamic> params = _mergeParams(json);
    final String? rawType = _firstNonEmptyString(json, <String>[
      'action',
      'intent',
      'name',
      'type',
    ]) ??
        _firstNonEmptyString(params, <String>[
          'action',
          'intent',
          'name',
          'type',
        ]);

    final NeoDeviceActionType? actionType = resolveActionType(rawType);
    if (actionType == null) {
      return NeoActionResult(
        executed: false,
        message:
            'Unsupported device action type: ${rawType ?? 'unknown'}.',
      );
    }

    switch (actionType) {
      case NeoDeviceActionType.call:
        return _executeCall(params);
      case NeoDeviceActionType.alarm:
        return _executeAlarm(params);
      case NeoDeviceActionType.reminder:
        return _executeCalendarEntry(params, isMeeting: false);
      case NeoDeviceActionType.meeting:
        return _executeCalendarEntry(params, isMeeting: true);
      case NeoDeviceActionType.gmeet:
        return _executeGoogleMeet(params);
    }
  }

  Map<String, dynamic> _mergeParams(Map<String, dynamic> root) {
    final Map<String, dynamic> merged = Map<String, dynamic>.from(root);
    for (final String nestedKey in <String>['payload', 'params', 'arguments', 'data']) {
      final dynamic nested = root[nestedKey];
      if (nested is Map) {
        nested.forEach((dynamic k, dynamic v) {
          merged.putIfAbsent(k.toString(), () => v);
        });
      }
    }
    return merged;
  }

  Future<NeoActionResult> _executeCall(Map<String, dynamic> params) async {
    final String rawPhone = _firstNonEmptyString(params, <String>[
          'phone',
          'number',
          'phone_number',
        ]) ??
        '';
    final String rawTarget = _firstNonEmptyString(params, <String>[
          'target',
          'recipient',
          'contact',
          'contact_name',
          'person',
          'to',
        ]) ??
        rawPhone;

    if (rawTarget.isEmpty) {
      return const NeoActionResult(
        executed: false,
        actionType: NeoDeviceActionType.call,
        message: 'Please provide a contact name or phone number to call.',
      );
    }

    String displayTarget = rawTarget;
    String digits = _extractDialableNumber(
      rawPhone.isNotEmpty ? rawPhone : rawTarget,
    );

    // Treat input as a spoken/text contact name when it contains letters.
    final bool looksLikeName =
        digits.isEmpty || RegExp(r'[A-Za-z\u0B80-\u0BFF]').hasMatch(rawTarget);

    if (digits.isEmpty || (rawPhone.isEmpty && looksLikeName)) {
      if (!_isAndroid) {
        return NeoActionResult(
          executed: false,
          actionType: NeoDeviceActionType.call,
          requiresManualLaunch: true,
          message:
              'Contact lookup and calling run on your Android device (target: $rawTarget).',
        );
      }

      final NeoPermissionCheckResult contactsCheck =
          await _permissionManager.ensurePermission(
        Permission.contacts,
        featureLabel: 'Contacts',
      );
      if (!contactsCheck.granted) {
        return NeoActionResult(
          executed: false,
          actionType: NeoDeviceActionType.call,
          permissionDenied: true,
          requiresAppSettings: contactsCheck.permanentlyDenied,
          message: contactsCheck.permanentlyDenied
              ? 'Contacts permission is permanently denied. Enable Contacts in Android Settings -> Apps -> NEO AI, or say the phone number directly.'
              : 'Contacts permission was denied, so I could not look up "$rawTarget". Allow Contacts access or say the phone number.',
        );
      }

      final _MatchedContact? match = await _findContactByName(rawTarget);
      if (match == null) {
        return NeoActionResult(
          executed: false,
          actionType: NeoDeviceActionType.call,
          message:
              'No phone contact matching "$rawTarget" with a phone number was found on this device.',
        );
      }
      displayTarget = match.displayName;
      digits = match.phoneNumber;
    }

    if (!_isAndroid) {
      return NeoActionResult(
        executed: false,
        actionType: NeoDeviceActionType.call,
        requiresManualLaunch: true,
        resolvedTarget: digits,
        message:
            'Phone calling works on Android devices (resolved $displayTarget: $digits).',
      );
    }

    final NeoPermissionCheckResult callCheck =
        await _permissionManager.ensurePermission(
      Permission.phone,
      featureLabel: 'Phone call',
    );

    if (callCheck.granted) {
      final bool placed = await _intentLauncher(
        action: 'android.intent.action.CALL',
        data: 'tel:$digits',
      );
      if (placed) {
        return NeoActionResult(
          executed: true,
          actionType: NeoDeviceActionType.call,
          resolvedTarget: digits,
          message: 'Calling $displayTarget ($digits)...',
        );
      }
    }

    // Graceful fallback: open system Phone Dialer pre-filled if CALL_PHONE is denied.
    final bool dialed = await _uriLauncher(Uri(scheme: 'tel', path: digits));
    if (dialed) {
      return NeoActionResult(
        executed: true,
        actionType: NeoDeviceActionType.call,
        fallbackUsed: true,
        permissionDenied: !callCheck.granted,
        requiresAppSettings: callCheck.permanentlyDenied,
        resolvedTarget: digits,
        message: callCheck.granted
            ? 'Opened dialer for $displayTarget ($digits).'
            : 'Phone call permission was denied — opened the dialer with $displayTarget ($digits) ready to tap Call.',
      );
    }

    return NeoActionResult(
      executed: false,
      actionType: NeoDeviceActionType.call,
      permissionDenied: !callCheck.granted,
      requiresAppSettings: callCheck.permanentlyDenied,
      resolvedTarget: digits,
      message: callCheck.granted
          ? 'Could not launch phone dialer for $displayTarget ($digits).'
          : callCheck.message,
    );
  }

  /// Resolves a phone contact's display name and dialable number using device Contacts.
  Future<({bool granted, bool permanentlyDenied, String? displayName, String? phoneNumber, String? errorMessage})>
      lookupContactNumber(String query) async {
    final String cleanQuery = query.trim();
    if (cleanQuery.isEmpty) {
      return (
        granted: true,
        permanentlyDenied: false,
        displayName: null,
        phoneNumber: null,
        errorMessage: 'Empty contact name.',
      );
    }

    final String directDigits = _extractDialableNumber(cleanQuery);
    if (directDigits.isNotEmpty &&
        !RegExp(r'[A-Za-z\u0B80-\u0BFF]').hasMatch(cleanQuery)) {
      return (
        granted: true,
        permanentlyDenied: false,
        displayName: cleanQuery,
        phoneNumber: directDigits,
        errorMessage: null,
      );
    }

    if (!_isAndroid) {
      return (
        granted: false,
        permanentlyDenied: false,
        displayName: null,
        phoneNumber: null,
        errorMessage: 'Contacts lookup runs on Android devices.',
      );
    }

    final NeoPermissionCheckResult contactsCheck =
        await _permissionManager.ensurePermission(
      Permission.contacts,
      featureLabel: 'Contacts',
    );
    if (!contactsCheck.granted) {
      return (
        granted: false,
        permanentlyDenied: contactsCheck.permanentlyDenied,
        displayName: null,
        phoneNumber: null,
        errorMessage: contactsCheck.message,
      );
    }

    final _MatchedContact? match = await _findContactByName(cleanQuery);
    if (match == null) {
      return (
        granted: true,
        permanentlyDenied: false,
        displayName: null,
        phoneNumber: null,
        errorMessage: 'No contact matching "$cleanQuery" was found on this phone.',
      );
    }

    return (
      granted: true,
      permanentlyDenied: false,
      displayName: match.displayName,
      phoneNumber: match.phoneNumber,
      errorMessage: null,
    );
  }

  String _stripNonWord(String raw) => raw
      .replaceAll(RegExp(r'[^\p{L}\p{N}\s]', unicode: true), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim()
      .toLowerCase();

  Future<_MatchedContact?> _findContactByName(String query) async {
    try {
      final List<Contact> contacts = await _contactsLoader();
      final String needle = _stripNonWord(query);
      if (needle.isEmpty) {
        return null;
      }

      Contact? startsWithCandidate;
      Contact? containsCandidate;

      for (final Contact c in contacts) {
        if (c.phones.isEmpty) {
          continue;
        }
        final String full = _stripNonWord(c.displayName);
        final String first = _stripNonWord(c.name.first);
        final String last = _stripNonWord(c.name.last);

        if (full == needle || first == needle || last == needle) {
          return _toMatchedContact(c);
        }
        if (startsWithCandidate == null &&
            (full.startsWith(needle) || first.startsWith(needle))) {
          startsWithCandidate = c;
        } else if (containsCandidate == null && full.contains(needle)) {
          containsCandidate = c;
        }
      }

      final Contact? fallback = startsWithCandidate ?? containsCandidate;
      return fallback == null ? null : _toMatchedContact(fallback);
    } catch (_) {
      return null;
    }
  }

  _MatchedContact? _toMatchedContact(Contact contact) {
    for (final Phone phone in contact.phones) {
      final String clean = _extractDialableNumber(phone.number);
      if (clean.isNotEmpty) {
        return _MatchedContact(
          displayName: contact.displayName.trim().isNotEmpty
              ? contact.displayName.trim()
              : clean,
          phoneNumber: clean,
        );
      }
    }
    return null;
  }

  Future<NeoActionResult> _executeAlarm(Map<String, dynamic> params) async {
    final ({int hour, int minute})? parsedTime = _parseHourMinute(params);
    if (parsedTime == null) {
      return const NeoActionResult(
        executed: false,
        actionType: NeoDeviceActionType.alarm,
        message:
            'Could not determine the alarm time. Please specify an hour and minute such as 06:30 or 7:00 AM.',
      );
    }

    final String label = _firstNonEmptyString(params, <String>[
          'message',
          'label',
          'title',
          'task',
          'name',
        ]) ??
        'NEO AI Alarm';
    final String formatted =
        '${parsedTime.hour.toString().padLeft(2, '0')}:${parsedTime.minute.toString().padLeft(2, '0')}';

    if (!_isAndroid) {
      return NeoActionResult(
        executed: false,
        actionType: NeoDeviceActionType.alarm,
        requiresManualLaunch: true,
        resolvedTarget: formatted,
        message: 'Alarms can be set on Android Clock ($formatted — $label).',
      );
    }

    final bool launched = await _intentLauncher(
      action: 'android.intent.action.SET_ALARM',
      arguments: <String, dynamic>{
        'android.intent.extra.alarm.HOUR': parsedTime.hour,
        'android.intent.extra.alarm.MINUTES': parsedTime.minute,
        'android.intent.extra.alarm.MESSAGE': label,
        'android.intent.extra.alarm.SKIP_UI': false,
      },
    );

    if (launched) {
      return NeoActionResult(
        executed: true,
        actionType: NeoDeviceActionType.alarm,
        resolvedTarget: formatted,
        message: 'Alarm set for $formatted ($label).',
      );
    }

    return NeoActionResult(
      executed: false,
      actionType: NeoDeviceActionType.alarm,
      resolvedTarget: formatted,
      message:
          'No Android Clock app responded to the alarm intent for $formatted.',
    );
  }

  Future<NeoActionResult> _executeCalendarEntry(
    Map<String, dynamic> params, {
    required bool isMeeting,
  }) async {
    final NeoDeviceActionType actionType =
        isMeeting ? NeoDeviceActionType.meeting : NeoDeviceActionType.reminder;

    final String title = _firstNonEmptyString(params, <String>[
          'title',
          'subject',
          'task',
          'message',
          'label',
          'target',
        ]) ??
        (isMeeting ? 'NEO AI Meeting' : 'NEO AI Reminder');
    final String description = _firstNonEmptyString(params, <String>[
          'description',
          'notes',
          'note',
          'details',
          'subtitle',
        ]) ??
        'Created by NEO AI';
    final String location = _firstNonEmptyString(params, <String>[
          'location',
          'url',
          'meet_url',
        ]) ??
        '';

    if (!_isAndroid) {
      return NeoActionResult(
        executed: false,
        actionType: actionType,
        requiresManualLaunch: true,
        resolvedTarget: title,
        message:
            'Calendar ${isMeeting ? 'meetings' : 'reminders'} open in the Android Calendar app on mobile devices ($title).',
      );
    }

    final NeoPermissionCheckResult calendarCheck =
        await _permissionManager.ensurePermission(
      Permission.calendarFullAccess,
      featureLabel: 'Calendar',
    );
    if (!calendarCheck.granted) {
      return NeoActionResult(
        executed: false,
        actionType: actionType,
        permissionDenied: true,
        requiresAppSettings: calendarCheck.permanentlyDenied,
        message: calendarCheck.permanentlyDenied
            ? 'Calendar permission is permanently denied. Enable Calendar in Android Settings -> Apps -> NEO AI to add "$title".'
            : 'Calendar permission was denied. Allow Calendar access to save "$title" to your device calendar.',
      );
    }

    final ({DateTime start, DateTime end}) range =
        _parseEventRange(params, defaultDurationMinutes: isMeeting ? 60 : 30);

    final bool launched = await _intentLauncher(
      action: 'android.intent.action.INSERT',
      data: 'content://com.android.calendar/events',
      type: 'vnd.android.cursor.dir/event',
      arguments: <String, dynamic>{
        'title': title,
        'description': description,
        'beginTime': range.start.millisecondsSinceEpoch,
        'endTime': range.end.millisecondsSinceEpoch,
        'allDay': false,
        if (location.isNotEmpty) 'eventLocation': location,
      },
    );

    if (launched) {
      return NeoActionResult(
        executed: true,
        actionType: actionType,
        resolvedTarget: title,
        message:
            'Opened Calendar to save ${isMeeting ? 'meeting' : 'reminder'}: $title.',
      );
    }

    return NeoActionResult(
      executed: false,
      actionType: actionType,
      resolvedTarget: title,
      message: 'No Calendar app could handle saving "$title" on this device.',
    );
  }

  Future<NeoActionResult> _executeGoogleMeet(Map<String, dynamic> params) async {
    final String rawUrl = _firstNonEmptyString(params, <String>[
          'url',
          'meet_url',
          'meeting_url',
          'link',
          'target',
        ]) ??
        'https://meet.google.com/new';

    final String normalizedUrl = rawUrl.startsWith('http://') ||
            rawUrl.startsWith('https://')
        ? rawUrl
        : (rawUrl.contains('meet.google.com')
            ? 'https://$rawUrl'
            : 'https://meet.google.com/new');

    final Uri? uri = Uri.tryParse(normalizedUrl);
    if (uri == null ||
        (uri.scheme.toLowerCase() != 'https' &&
            uri.scheme.toLowerCase() != 'http')) {
      return const NeoActionResult(
        executed: false,
        actionType: NeoDeviceActionType.gmeet,
        message: 'Invalid Google Meet URL.',
      );
    }

    final bool launched = await _uriLauncher(uri);
    if (launched) {
      return NeoActionResult(
        executed: true,
        actionType: NeoDeviceActionType.gmeet,
        resolvedTarget: uri.toString(),
        message: 'Launching Google Meet (${uri.toString()})...',
      );
    }

    return NeoActionResult(
      executed: false,
      actionType: NeoDeviceActionType.gmeet,
      requiresManualLaunch: true,
      resolvedTarget: uri.toString(),
      message: 'Could not automatically open Google Meet (${uri.toString()}).',
    );
  }

  ({int hour, int minute})? _parseHourMinute(Map<String, dynamic> params) {
    final dynamic rawHour = params['hour'];
    final dynamic rawMinute = params['minute'] ?? params['minutes'];
    if (rawHour is num) {
      final int hour = rawHour.toInt();
      final int minute = rawMinute is num ? rawMinute.toInt() : 0;
      if (hour >= 0 && hour <= 23 && minute >= 0 && minute <= 59) {
        return (hour: hour, minute: minute);
      }
    }

    final String? timeStr = _firstNonEmptyString(params, <String>[
      'time',
      'at',
      'alarm_time',
      'start_time',
    ]);
    if (timeStr == null) {
      return null;
    }

    final RegExp matchPattern = RegExp(
      r'(\d{1,2})(?::(\d{2}))?\s*(am|pm)?',
      caseSensitive: false,
    );
    final RegExpMatch? m = matchPattern.firstMatch(timeStr);
    if (m == null) {
      return null;
    }

    int hour = int.tryParse(m.group(1) ?? '') ?? -1;
    final int minute = int.tryParse(m.group(2) ?? '0') ?? 0;
    final String meridiem = (m.group(3) ?? '').toLowerCase();

    if (hour < 0 || minute < 0 || minute > 59) {
      return null;
    }
    if (meridiem == 'pm' && hour < 12) {
      hour += 12;
    } else if (meridiem == 'am' && hour == 12) {
      hour = 0;
    }
    if (hour > 23) {
      return null;
    }
    return (hour: hour, minute: minute);
  }

  ({DateTime start, DateTime end}) _parseEventRange(
    Map<String, dynamic> params, {
    required int defaultDurationMinutes,
  }) {
    final DateTime now = DateTime.now();
    DateTime? start;

    final String? isoStart = _firstNonEmptyString(params, <String>[
      'start_time',
      'begin_time',
      'datetime',
      'start',
    ]);
    if (isoStart != null) {
      start = DateTime.tryParse(isoStart);
    }

    if (start == null) {
      final String? dateStr = _firstNonEmptyString(params, <String>['date']);
      final DateTime? parsedDate =
          dateStr != null ? DateTime.tryParse(dateStr) : null;
      final ({int hour, int minute})? hm = _parseHourMinute(params);

      if (parsedDate != null && hm != null) {
        start = DateTime(
          parsedDate.year,
          parsedDate.month,
          parsedDate.day,
          hm.hour,
          hm.minute,
        );
      } else if (parsedDate != null) {
        start = DateTime(
          parsedDate.year,
          parsedDate.month,
          parsedDate.day,
          9,
          0,
        );
      } else if (hm != null) {
        DateTime candidate = DateTime(
          now.year,
          now.month,
          now.day,
          hm.hour,
          hm.minute,
        );
        if (candidate.isBefore(now)) {
          candidate = candidate.add(const Duration(days: 1));
        }
        start = candidate;
      }
    }

    start ??= DateTime(now.year, now.month, now.day, now.hour, 0)
        .add(const Duration(hours: 1));

    DateTime? end;
    final String? isoEnd = _firstNonEmptyString(params, <String>[
      'end_time',
      'end',
    ]);
    if (isoEnd != null) {
      end = DateTime.tryParse(isoEnd);
    }

    final dynamic durationVal = params['duration_minutes'];
    final int durationMinutes =
        durationVal is num && durationVal > 0
            ? durationVal.toInt()
            : defaultDurationMinutes;

    if (end == null || !end.isAfter(start)) {
      end = start.add(Duration(minutes: durationMinutes));
    }

    return (start: start, end: end);
  }

  String _extractDialableNumber(String input) {
    final String trimmed = input.trim();
    if (trimmed.isEmpty) {
      return '';
    }
    final bool hasLeadingPlus = trimmed.startsWith('+');
    final String digitsOnly = trimmed.replaceAll(RegExp(r'\D'), '');
    if (digitsOnly.length < 3) {
      return '';
    }
    return hasLeadingPlus ? '+$digitsOnly' : digitsOnly;
  }

  String? _firstNonEmptyString(Map<String, dynamic> map, List<String> keys) {
    for (final String key in keys) {
      final dynamic value = map[key];
      if (value is String && value.trim().isNotEmpty) {
        return value.trim();
      }
    }
    return null;
  }
}

class _MatchedContact {
  const _MatchedContact({
    required this.displayName,
    required this.phoneNumber,
  });

  final String displayName;
  final String phoneNumber;
}

final neoActionHandlerProvider = Provider<NeoActionHandler>(
  (Ref ref) => NeoActionHandler(ref.watch(neoPermissionManagerProvider)),
);
