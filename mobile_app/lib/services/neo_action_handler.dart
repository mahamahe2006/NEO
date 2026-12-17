import 'dart:convert';

import 'package:android_intent_plus/android_intent.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_contacts/flutter_contacts.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:url_launcher/url_launcher.dart';

import 'neo_permission_manager.dart';

/// Supported device automation commands parsed from AI model JSON outputs.
enum NeoDeviceActionType { call, alarm, reminder, meeting, gmeet }

/// Contact option surfaced when multiple contacts match a user's command.
class NeoContactCandidate {
  const NeoContactCandidate({
    required this.id,
    required this.displayName,
    this.phoneNumber,
    this.email,
  });

  final String id;
  final String displayName;
  final String? phoneNumber;
  final String? email;

  String get primaryDetail => (phoneNumber != null && phoneNumber!.isNotEmpty)
      ? phoneNumber!
      : (email ?? '');
}

/// Multi-match search outcome from device Contacts.
class NeoContactLookupResult {
  const NeoContactLookupResult({
    required this.permissionGranted,
    required this.permanentlyDenied,
    this.matches = const <NeoContactCandidate>[],
    this.errorMessage,
  });

  final bool permissionGranted;
  final bool permanentlyDenied;
  final List<NeoContactCandidate> matches;
  final String? errorMessage;
}

/// Pending action waiting for the user to pick one matching contact or cancel.
class PendingContactSelection {
  const PendingContactSelection({
    required this.actionType,
    required this.queryName,
    required this.matches,
    this.originalPayload = const <String, dynamic>{},
    this.sourceActionName,
    this.sourceActionId,
  });

  final NeoDeviceActionType actionType;
  final String queryName;
  final List<NeoContactCandidate> matches;
  final Map<String, dynamic> originalPayload;
  final String? sourceActionName;
  final int? sourceActionId;

  PendingContactSelection copyWith({
    int? sourceActionId,
    String? sourceActionName,
  }) {
    return PendingContactSelection(
      actionType: actionType,
      queryName: queryName,
      matches: matches,
      originalPayload: originalPayload,
      sourceActionName: sourceActionName ?? this.sourceActionName,
      sourceActionId: sourceActionId ?? this.sourceActionId,
    );
  }
}

/// Outcome of parsing a user's voice or text reply against pending contacts.
class ContactFollowUpResolution {
  const ContactFollowUpResolution({this.selected, this.isCancel = false});

  final NeoContactCandidate? selected;
  final bool isCancel;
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
    this.needsDisambiguation = false,
    this.contactMatches = const <NeoContactCandidate>[],
    this.pendingSelection,
    this.resolvedTarget,
  });

  final bool executed;
  final String message;
  final NeoDeviceActionType? actionType;
  final bool fallbackUsed;
  final bool permissionDenied;
  final bool requiresAppSettings;
  final bool requiresManualLaunch;
  final bool needsDisambiguation;
  final List<NeoContactCandidate> contactMatches;
  final PendingContactSelection? pendingSelection;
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
  }) : _intentLauncher = intentLauncher ?? _defaultIntentLauncher,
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
    final String? rawType =
        _firstNonEmptyString(json, <String>[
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
        message: 'Unsupported device action type: ${rawType ?? 'unknown'}.',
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
    for (final String nestedKey in <String>[
      'payload',
      'params',
      'arguments',
      'data',
    ]) {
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
    final String rawPhone =
        _firstNonEmptyString(params, <String>[
          'phone',
          'number',
          'phone_number',
        ]) ??
        '';
    final String rawTarget =
        _firstNonEmptyString(params, <String>[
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
      final NeoContactLookupResult lookup = await searchContacts(rawTarget);
      if (!lookup.permissionGranted) {
        return NeoActionResult(
          executed: false,
          actionType: NeoDeviceActionType.call,
          permissionDenied: true,
          requiresAppSettings: lookup.permanentlyDenied,
          message:
              lookup.errorMessage ??
              'Contacts permission is required to call "$rawTarget".',
        );
      }
      if (lookup.matches.isEmpty) {
        return NeoActionResult(
          executed: false,
          actionType: NeoDeviceActionType.call,
          message:
              'I searched your contacts, but could not find anyone named "$rawTarget".',
        );
      }
      if (lookup.matches.length > 1) {
        final String listLabel = lookup.matches
            .map((NeoContactCandidate c) => c.displayName)
            .join(', ');
        return NeoActionResult(
          executed: false,
          actionType: NeoDeviceActionType.call,
          needsDisambiguation: true,
          contactMatches: lookup.matches,
          pendingSelection: PendingContactSelection(
            actionType: NeoDeviceActionType.call,
            queryName: rawTarget,
            matches: lookup.matches,
            originalPayload: params,
            sourceActionName: 'call_phone',
          ),
          message:
              'I found ${lookup.matches.length} contacts matching \'$rawTarget\': $listLabel. Which one would you like me to call?',
        );
      }
      final NeoContactCandidate unique = lookup.matches.first;
      displayTarget = unique.displayName;
      digits = unique.phoneNumber ?? '';
    }

    return _placeCallToNumber(displayTarget: displayTarget, digits: digits);
  }

  Future<NeoActionResult> _placeCallToNumber({
    required String displayTarget,
    required String digits,
  }) async {
    if (digits.isEmpty) {
      return NeoActionResult(
        executed: false,
        actionType: NeoDeviceActionType.call,
        message: 'No phone number found for $displayTarget.',
      );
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

    final NeoPermissionCheckResult callCheck = await _permissionManager
        .ensurePermission(Permission.phone, featureLabel: 'Phone call');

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

  /// Searches all matching contacts on-device (`0`, `1`, or `2+` candidates) without
  /// stopping at `.firstOrNull` so duplicate contacts (e.g. "Maha" & "Maha (Clg)") prompt cleanly.
  Future<NeoContactLookupResult> searchContacts(
    String query, {
    bool requireEmailOrPhone = false,
  }) async {
    final String cleanQuery = query.trim();
    if (cleanQuery.isEmpty) {
      return const NeoContactLookupResult(
        permissionGranted: true,
        permanentlyDenied: false,
      );
    }

    if (!_isAndroid) {
      return const NeoContactLookupResult(
        permissionGranted: false,
        permanentlyDenied: false,
        errorMessage: 'Contacts lookup runs on Android devices.',
      );
    }

    final NeoPermissionCheckResult contactsCheck = await _permissionManager
        .ensurePermission(Permission.contacts, featureLabel: 'Contacts');
    if (!contactsCheck.granted) {
      return NeoContactLookupResult(
        permissionGranted: false,
        permanentlyDenied: contactsCheck.permanentlyDenied,
        errorMessage: contactsCheck.permanentlyDenied
            ? 'Contacts permission is permanently denied. Enable Contacts in Android Settings -> Apps -> NEO AI, or say the phone number directly.'
            : 'Contacts permission was denied, so I could not look up "$cleanQuery". Allow Contacts access or say the phone number.',
      );
    }

    final List<NeoContactCandidate> matches = await _findAllContactsByName(
      cleanQuery,
      requireEmailOrPhone: requireEmailOrPhone,
    );
    return NeoContactLookupResult(
      permissionGranted: true,
      permanentlyDenied: false,
      matches: matches,
    );
  }

  /// Resolves a phone contact's display name and dialable number using device Contacts.
  Future<
    ({
      bool granted,
      bool permanentlyDenied,
      String? displayName,
      String? phoneNumber,
      String? errorMessage,
    })
  >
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

    final NeoContactLookupResult lookup = await searchContacts(cleanQuery);
    if (!lookup.permissionGranted) {
      return (
        granted: false,
        permanentlyDenied: lookup.permanentlyDenied,
        displayName: null,
        phoneNumber: null,
        errorMessage: lookup.errorMessage,
      );
    }
    if (lookup.matches.isEmpty) {
      return (
        granted: true,
        permanentlyDenied: false,
        displayName: null,
        phoneNumber: null,
        errorMessage:
            'I searched your contacts, but could not find anyone named "$cleanQuery".',
      );
    }

    final NeoContactCandidate primary = lookup.matches.first;
    return (
      granted: true,
      permanentlyDenied: false,
      displayName: primary.displayName,
      phoneNumber: primary.phoneNumber,
      errorMessage: null,
    );
  }

  /// Executes a previously paused [PendingContactSelection] using the user's chosen [selected] contact.
  Future<NeoActionResult> executeWithSelectedContact(
    PendingContactSelection pending,
    NeoContactCandidate selected,
  ) async {
    final Map<String, dynamic> resolvedParams = Map<String, dynamic>.from(
      pending.originalPayload,
    );
    resolvedParams['recipient'] = selected.displayName;
    if (selected.phoneNumber != null && selected.phoneNumber!.isNotEmpty) {
      resolvedParams['phone'] = selected.phoneNumber;
    }
    if (selected.email != null && selected.email!.isNotEmpty) {
      resolvedParams['attendee_email'] = selected.email;
    }
    resolvedParams['_resolved_contact_name'] = selected.displayName;

    switch (pending.actionType) {
      case NeoDeviceActionType.call:
        return _placeCallToNumber(
          displayTarget: selected.displayName,
          digits: selected.phoneNumber ?? '',
        );
      case NeoDeviceActionType.meeting:
      case NeoDeviceActionType.reminder:
        return _executeCalendarEntry(
          resolvedParams,
          isMeeting: pending.actionType == NeoDeviceActionType.meeting,
          skipContactLookup: true,
        );
      case NeoDeviceActionType.gmeet:
        return _executeGoogleMeet(resolvedParams, skipContactLookup: true);
      case NeoDeviceActionType.alarm:
        return _executeAlarm(resolvedParams);
    }
  }

  /// Resolves a conversational follow-up reply (e.g. `"Maha clg"`, `"2"`, `"the second one"`, `"Cancel"`)
  /// against [matches] so voice and text replies choose the exact intended contact cleanly.
  static ContactFollowUpResolution resolveContactSelectionInput(
    String rawInput,
    List<NeoContactCandidate> matches,
  ) {
    final String trimmed = rawInput.trim();
    if (trimmed.isEmpty || matches.isEmpty) {
      return const ContactFollowUpResolution();
    }

    final String lowerNorm = _stripNonWordStatic(trimmed);
    if (RegExp(
      r'^(cancel|stop|no|nope|abort|never\s*mind|dont|do\s+not|vendam|venam|illa)$',
    ).hasMatch(lowerNorm)) {
      return const ContactFollowUpResolution(isCancel: true);
    }

    // Ordinal & numeric resolution ("1", "first", "the second one", "2nd", "last")
    final int? idx = _extractSelectionIndex(lowerNorm, matches.length);
    if (idx != null && idx >= 0 && idx < matches.length) {
      return ContactFollowUpResolution(selected: matches[idx]);
    }

    // Name / tag matching ("Maha (Clg)", "maha clg", "clg")
    final List<String> queryTokens = lowerNorm
        .split(' ')
        .where((String t) => t.isNotEmpty)
        .toList();
    if (queryTokens.isEmpty) {
      return const ContactFollowUpResolution();
    }

    NeoContactCandidate? exactMatch;
    final List<NeoContactCandidate> tokenMatches = <NeoContactCandidate>[];
    final String rawLower = trimmed.toLowerCase();

    for (final NeoContactCandidate candidate in matches) {
      final String candNorm = _stripNonWordStatic(candidate.displayName);
      final String candLower = candidate.displayName.trim().toLowerCase();
      if (candLower == rawLower || candNorm == lowerNorm) {
        exactMatch = candidate;
        break;
      }
      final bool containsAllTokens = queryTokens.every(
        (String token) => candNorm.contains(token),
      );
      if (containsAllTokens || candLower.contains(rawLower)) {
        tokenMatches.add(candidate);
      }
    }

    if (exactMatch != null) {
      return ContactFollowUpResolution(selected: exactMatch);
    }
    if (tokenMatches.length == 1) {
      return ContactFollowUpResolution(selected: tokenMatches.first);
    }
    return const ContactFollowUpResolution();
  }

  static int? _extractSelectionIndex(String lowerNorm, int totalCount) {
    if (lowerNorm == 'last' || lowerNorm == 'last one') {
      return totalCount - 1;
    }
    final RegExp digitRegex = RegExp(r'\b(\d+)\b');
    final RegExpMatch? digitMatch = digitRegex.firstMatch(lowerNorm);
    if (digitMatch != null) {
      final int? n = int.tryParse(digitMatch.group(1) ?? '');
      if (n != null && n >= 1 && n <= totalCount) {
        return n - 1;
      }
    }
    // Check explicit ordinals before cardinal words so phrases like
    // "the second one" match "second" instead of the trailing pronoun "one".
    const Map<String, int> ordinals = <String, int>{
      'first': 0,
      '1st': 0,
      'second': 1,
      '2nd': 1,
      'third': 2,
      '3rd': 2,
      'fourth': 3,
      '4th': 3,
      'fifth': 4,
      '5th': 4,
    };
    for (final MapEntry<String, int> entry in ordinals.entries) {
      if (RegExp('\\b${entry.key}\\b').hasMatch(lowerNorm) &&
          entry.value < totalCount) {
        return entry.value;
      }
    }
    const Map<String, int> cardinals = <String, int>{
      'one': 0,
      'two': 1,
      'three': 2,
      'four': 3,
      'five': 4,
    };
    for (final MapEntry<String, int> entry in cardinals.entries) {
      if (RegExp('\\b${entry.key}\\b').hasMatch(lowerNorm) &&
          entry.value < totalCount) {
        return entry.value;
      }
    }
    return null;
  }

  static final RegExp _emojiStripRegex = RegExp(
    r'[\u{1F000}-\u{1FAFF}\u{2600}-\u{27BF}\u{2300}-\u{23FF}\u{2B00}-\u{2BFF}\u{3030}\u{303D}\u{3297}\u{3299}\u{FE0E}\u{FE0F}\u{200D}\u{20E3}\p{So}]',
    unicode: true,
  );

  static String _collapseRepeatedLetters(String input) =>
      input.replaceAll(RegExp(r'(.)\1+'), r'$1');

  static int _editDistance(String a, String b) {
    if (a == b) return 0;
    if (a.isEmpty) return b.length;
    if (b.isEmpty) return a.length;
    List<int> prev = List<int>.generate(b.length + 1, (int i) => i);
    for (int i = 1; i <= a.length; i++) {
      final List<int> curr = List<int>.filled(b.length + 1, 0);
      curr[0] = i;
      for (int j = 1; j <= b.length; j++) {
        final int cost = a.codeUnitAt(i - 1) == b.codeUnitAt(j - 1) ? 0 : 1;
        final int del = prev[j] + 1;
        final int ins = curr[j - 1] + 1;
        final int sub = prev[j - 1] + cost;
        curr[j] = del < ins ? (del < sub ? del : sub) : (ins < sub ? ins : sub);
      }
      prev = curr;
    }
    return prev[b.length];
  }

  /// Produces a TTS- and UI-friendly contact label with emojis, variation
  /// selectors, and ZWJ sequences removed while keeping useful text like `(Clg)`.
  static String cleanDisplayName(String raw) {
    final String stripped = raw
        .replaceAll(_emojiStripRegex, ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    return stripped.isNotEmpty ? stripped : raw.trim();
  }

  /// Normalizes a contact name for fuzzy comparison by removing emojis,
  /// symbols, variation selectors, ZWJ sequences, and punctuation, collapsing
  /// whitespace, and lowercasing.
  static String _normalizeContactName(String raw) => raw
      .replaceAll(_emojiStripRegex, ' ')
      .replaceAll(RegExp(r'[^\p{L}\p{M}\p{N}\s]', unicode: true), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim()
      .toLowerCase();

  static String _stripNonWordStatic(String raw) => _normalizeContactName(raw);

  /// Normalizes a phone number to its trailing 10 digits (e.g. `+91 98765-43210`
  /// and `09876543210` both normalize to `9876543210`) for deduplication.
  static String _normalizePhone(String raw) {
    final String digits = raw.replaceAll(RegExp(r'\D'), '');
    if (digits.length > 10) {
      return digits.substring(digits.length - 10);
    }
    return digits;
  }

  Future<List<NeoContactCandidate>> _findAllContactsByName(
    String query, {
    required bool requireEmailOrPhone,
  }) async {
    try {
      final List<Contact> contacts = await _contactsLoader();
      final String rawLower = query.trim().toLowerCase();
      final String needle = _normalizeContactName(query);
      if (needle.isEmpty && rawLower.isEmpty) {
        return const <NeoContactCandidate>[];
      }

      final List<String> queryTokens = needle
          .split(' ')
          .where((String s) => s.isNotEmpty)
          .toList();
      final Map<String, _DedupedCandidate> byKey =
          <String, _DedupedCandidate>{};

      for (final Contact c in contacts) {
        final String rawDisplay = c.displayName.trim();
        final String cleanedDisplay = cleanDisplayName(rawDisplay);
        final bool hadEmoji =
            rawDisplay.isNotEmpty && cleanedDisplay != rawDisplay;

        final String normFull = _normalizeContactName(rawDisplay);
        final String normFirst = _normalizeContactName(c.name.first);
        final String normLast = _normalizeContactName(c.name.last);

        final bool matches;
        if (needle.isNotEmpty) {
          matches =
              (rawLower.isNotEmpty &&
                  rawDisplay.toLowerCase().contains(rawLower)) ||
              normFull.contains(needle) ||
              normFirst == needle ||
              normLast == needle ||
              (queryTokens.length > 1 &&
                  queryTokens.every((String t) => normFull.contains(t)));
        } else {
          matches = rawDisplay.toLowerCase().contains(rawLower);
        }
        if (!matches) {
          continue;
        }

        final bool isExactOrPrefix = needle.isNotEmpty
            ? (normFull == needle ||
                  normFirst == needle ||
                  normFull.startsWith(needle))
            : rawDisplay.toLowerCase().startsWith(rawLower);

        final List<_ExtractedCandidate> extracted = _toContactCandidates(
          c,
          cleanedDisplayName: cleanedDisplay,
          requireEmailOrPhone: requireEmailOrPhone,
        );

        for (final _ExtractedCandidate item in extracted) {
          final _DedupedCandidate? existing = byKey[item.dedupeKey];
          if (existing == null) {
            byKey[item.dedupeKey] = _DedupedCandidate(
              candidate: item.candidate,
              hadEmoji: hadEmoji,
              isExactOrPrefix: isExactOrPrefix,
            );
          } else {
            byKey[item.dedupeKey] = _mergeCandidate(
              existing,
              incoming: item.candidate,
              incomingHadEmoji: hadEmoji,
              incomingExactOrPrefix: isExactOrPrefix,
            );
          }
        }
      }

      final List<NeoContactCandidate> exactAndPrefix = <NeoContactCandidate>[];
      final List<NeoContactCandidate> partial = <NeoContactCandidate>[];
      for (final _DedupedCandidate entry in byKey.values) {
        if (entry.isExactOrPrefix) {
          exactAndPrefix.add(entry.candidate);
        } else {
          partial.add(entry.candidate);
        }
      }

      if (exactAndPrefix.isNotEmpty || partial.isNotEmpty) {
        return <NeoContactCandidate>[...exactAndPrefix, ...partial];
      }

      // Phonetic / repeated-letter / minor spelling fallback (e.g. "elavarasaa" -> "Elavarasa 😍").
      if (needle.length >= 3) {
        final String collapsedNeedle = _collapseRepeatedLetters(needle);
        for (final Contact c in contacts) {
          final String rawDisplay = c.displayName.trim();
          final String cleanedDisplay = cleanDisplayName(rawDisplay);
          final bool hadEmoji =
              rawDisplay.isNotEmpty && cleanedDisplay != rawDisplay;
          final String normFull = _normalizeContactName(rawDisplay);
          final String normFirst = _normalizeContactName(c.name.first);
          if (normFull.isEmpty) continue;

          final String collapsedFull = _collapseRepeatedLetters(normFull);
          final String collapsedFirst = _collapseRepeatedLetters(normFirst);
          final bool fuzzyMatch =
              collapsedFull.contains(collapsedNeedle) ||
              collapsedFirst == collapsedNeedle ||
              (needle.length >= 5 &&
                  ((normFirst.length >= 4 &&
                          _editDistance(collapsedFirst, collapsedNeedle) <=
                              2) ||
                      _editDistance(collapsedFull, collapsedNeedle) <= 2));
          if (!fuzzyMatch) continue;

          final List<_ExtractedCandidate> extracted = _toContactCandidates(
            c,
            cleanedDisplayName: cleanedDisplay,
            requireEmailOrPhone: requireEmailOrPhone,
          );
          for (final _ExtractedCandidate item in extracted) {
            final _DedupedCandidate? existing = byKey[item.dedupeKey];
            if (existing == null) {
              byKey[item.dedupeKey] = _DedupedCandidate(
                candidate: item.candidate,
                hadEmoji: hadEmoji,
                isExactOrPrefix: true,
              );
            } else {
              byKey[item.dedupeKey] = _mergeCandidate(
                existing,
                incoming: item.candidate,
                incomingHadEmoji: hadEmoji,
                incomingExactOrPrefix: true,
              );
            }
          }
        }
        return byKey.values
            .map((_DedupedCandidate e) => e.candidate)
            .toList(growable: false);
      }

      return const <NeoContactCandidate>[];
    } catch (_) {
      return const <NeoContactCandidate>[];
    }
  }

  _DedupedCandidate _mergeCandidate(
    _DedupedCandidate existing, {
    required NeoContactCandidate incoming,
    required bool incomingHadEmoji,
    required bool incomingExactOrPrefix,
  }) {
    final bool existingHasEmail =
        existing.candidate.email != null &&
        existing.candidate.email!.isNotEmpty;
    final bool incomingHasEmail =
        incoming.email != null && incoming.email!.isNotEmpty;

    // Prefer the entry without stripped emojis; break ties in favor of an entry
    // that has an email address.
    final bool preferIncomingName =
        (existing.hadEmoji && !incomingHadEmoji) ||
        (existing.hadEmoji == incomingHadEmoji &&
            !existingHasEmail &&
            incomingHasEmail);

    final String chosenName = preferIncomingName
        ? incoming.displayName
        : existing.candidate.displayName;
    final String chosenId = preferIncomingName
        ? incoming.id
        : existing.candidate.id;
    final bool chosenHadEmoji = preferIncomingName
        ? incomingHadEmoji
        : existing.hadEmoji;

    final String? chosenPhone = _preferBetterPhone(
      existing.candidate.phoneNumber,
      incoming.phoneNumber,
    );
    final String? chosenEmail = existingHasEmail
        ? existing.candidate.email
        : (incomingHasEmail ? incoming.email : null);

    return _DedupedCandidate(
      candidate: NeoContactCandidate(
        id: chosenId,
        displayName: chosenName,
        phoneNumber: chosenPhone,
        email: chosenEmail,
      ),
      hadEmoji: chosenHadEmoji,
      isExactOrPrefix: existing.isExactOrPrefix || incomingExactOrPrefix,
    );
  }

  String? _preferBetterPhone(String? first, String? second) {
    if (first == null || first.isEmpty) {
      return second;
    }
    if (second == null || second.isEmpty) {
      return first;
    }
    if (!first.startsWith('+') && second.startsWith('+')) {
      return second;
    }
    return first;
  }

  List<_ExtractedCandidate> _toContactCandidates(
    Contact contact, {
    required String cleanedDisplayName,
    required bool requireEmailOrPhone,
  }) {
    // Deduplicate multiple identical numbers within the same contact.
    final Map<String, String> distinctPhonesByNorm = <String, String>{};
    for (final Phone phone in contact.phones) {
      final String clean = _extractDialableNumber(phone.number);
      if (clean.isEmpty) {
        continue;
      }
      final String normPhone = _normalizePhone(clean);
      if (normPhone.isEmpty) {
        continue;
      }
      distinctPhonesByNorm[normPhone] =
          _preferBetterPhone(distinctPhonesByNorm[normPhone], clean) ?? clean;
    }

    String? cleanEmail;
    for (final Email email in contact.emails) {
      final String trimmed = email.address.trim();
      if (trimmed.contains('@')) {
        cleanEmail = trimmed;
        break;
      }
    }

    if (!requireEmailOrPhone && distinctPhonesByNorm.isEmpty) {
      return const <_ExtractedCandidate>[];
    }
    if (requireEmailOrPhone &&
        distinctPhonesByNorm.isEmpty &&
        cleanEmail == null) {
      return const <_ExtractedCandidate>[];
    }

    final String? firstPhoneValue = distinctPhonesByNorm.isEmpty
        ? null
        : distinctPhonesByNorm.values.first;
    final String resolvedName = cleanedDisplayName.isNotEmpty
        ? cleanedDisplayName
        : (firstPhoneValue ?? cleanEmail ?? 'Unknown');

    // For Meetings / Google Meet (`requireEmailOrPhone == true`), keep one entry
    // per contact, keyed by normalized phone when available or email otherwise.
    if (requireEmailOrPhone) {
      final MapEntry<String, String>? firstPhone = distinctPhonesByNorm.isEmpty
          ? null
          : distinctPhonesByNorm.entries.first;
      final String key = firstPhone != null
          ? 'phone:${firstPhone.key}'
          : 'email:${cleanEmail!.toLowerCase()}';
      return <_ExtractedCandidate>[
        _ExtractedCandidate(
          dedupeKey: key,
          candidate: NeoContactCandidate(
            id: contact.id,
            displayName: resolvedName,
            phoneNumber: firstPhone?.value,
            email: cleanEmail,
          ),
        ),
      ];
    }

    // For Calls, emit one candidate per distinct normalized phone number so two
    // identical formatted numbers inside one contact collapse to 1 call target.
    return distinctPhonesByNorm.entries
        .map((MapEntry<String, String> entry) {
          return _ExtractedCandidate(
            dedupeKey: 'phone:${entry.key}',
            candidate: NeoContactCandidate(
              id: contact.id,
              displayName: resolvedName,
              phoneNumber: entry.value,
              email: cleanEmail,
            ),
          );
        })
        .toList(growable: false);
  }

  Future<NeoActionResult> _executeAlarm(Map<String, dynamic> params) async {
    final ({int hour, int minute})? parsedTime = _parseHourMinute(params);
    if (parsedTime == null) {
      return const NeoActionResult(
        executed: false,
        actionType: NeoDeviceActionType.alarm,
        message: 'Could not determine the alarm time. Please specify an hour and minute such as 06:30 or 7:00 AM.',
      );
    }

    final String label =
        _firstNonEmptyString(params, <String>[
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
    bool skipContactLookup = false,
  }) async {
    final NeoDeviceActionType actionType = isMeeting
        ? NeoDeviceActionType.meeting
        : NeoDeviceActionType.reminder;

    String? resolvedPerson = _firstNonEmptyString(params, <String>[
      '_resolved_contact_name',
      'recipient',
      'attendee',
      'with',
      'contact',
      'contact_name',
      'person',
    ]);
    String? attendeeEmail = _firstNonEmptyString(params, <String>[
      'attendee_email',
      'email',
    ]);

    if (isMeeting &&
        !skipContactLookup &&
        resolvedPerson != null &&
        _extractDialableNumber(resolvedPerson).isEmpty) {
      final NeoContactLookupResult lookup = await searchContacts(
        resolvedPerson,
        requireEmailOrPhone: true,
      );
      if (!lookup.permissionGranted) {
        return NeoActionResult(
          executed: false,
          actionType: NeoDeviceActionType.meeting,
          permissionDenied: true,
          requiresAppSettings: lookup.permanentlyDenied,
          message:
              lookup.errorMessage ??
              'Contacts permission is required to schedule with "$resolvedPerson".',
        );
      }
      if (lookup.matches.isEmpty) {
        return NeoActionResult(
          executed: false,
          actionType: NeoDeviceActionType.meeting,
          message:
              'I searched your contacts, but could not find anyone named "$resolvedPerson".',
        );
      }
      if (lookup.matches.length > 1) {
        final String listLabel = lookup.matches
            .map((NeoContactCandidate c) => c.displayName)
            .join(', ');
        return NeoActionResult(
          executed: false,
          actionType: NeoDeviceActionType.meeting,
          needsDisambiguation: true,
          contactMatches: lookup.matches,
          pendingSelection: PendingContactSelection(
            actionType: NeoDeviceActionType.meeting,
            queryName: resolvedPerson,
            matches: lookup.matches,
            originalPayload: params,
            sourceActionName: 'meeting',
          ),
          message:
              'I found ${lookup.matches.length} contacts matching \'$resolvedPerson\': $listLabel. Which one would you like me to schedule this meeting with?',
        );
      }
      final NeoContactCandidate unique = lookup.matches.first;
      resolvedPerson = unique.displayName;
      attendeeEmail ??= unique.email;
    }

    final String title =
        _firstNonEmptyString(params, <String>[
          'title',
          'subject',
          'task',
          'message',
          'label',
          'target',
        ]) ??
        (isMeeting
            ? (resolvedPerson != null
                  ? 'Meeting with $resolvedPerson'
                  : 'NEO AI Meeting')
            : 'NEO AI Reminder');
    final String baseDescription =
        _firstNonEmptyString(params, <String>[
          'description',
          'notes',
          'note',
          'details',
          'subtitle',
        ]) ??
        'Created by NEO AI';
    final String description =
        resolvedPerson != null && !baseDescription.contains(resolvedPerson)
        ? '$baseDescription (With: $resolvedPerson${attendeeEmail != null ? ' • $attendeeEmail' : ''})'
        : baseDescription;
    final String location =
        _firstNonEmptyString(params, <String>['location', 'url', 'meet_url']) ??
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

    final NeoPermissionCheckResult calendarCheck = await _permissionManager
        .ensurePermission(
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

    final ({DateTime start, DateTime end}) range = _parseEventRange(
      params,
      defaultDurationMinutes: isMeeting ? 60 : 30,
    );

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
        if (attendeeEmail != null && attendeeEmail.isNotEmpty)
          'android.intent.extra.EMAIL': attendeeEmail,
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

  Future<NeoActionResult> _executeGoogleMeet(
    Map<String, dynamic> params, {
    bool skipContactLookup = false,
  }) async {
    String? resolvedPerson = _firstNonEmptyString(params, <String>[
      '_resolved_contact_name',
      'recipient',
      'attendee',
      'with',
      'contact',
      'contact_name',
      'person',
    ]);

    if (!skipContactLookup &&
        resolvedPerson != null &&
        _extractDialableNumber(resolvedPerson).isEmpty &&
        !resolvedPerson.contains('meet.google.com')) {
      final NeoContactLookupResult lookup = await searchContacts(
        resolvedPerson,
        requireEmailOrPhone: true,
      );
      if (!lookup.permissionGranted) {
        return NeoActionResult(
          executed: false,
          actionType: NeoDeviceActionType.gmeet,
          permissionDenied: true,
          requiresAppSettings: lookup.permanentlyDenied,
          message:
              lookup.errorMessage ??
              'Contacts permission is required to start a Meet with "$resolvedPerson".',
        );
      }
      if (lookup.matches.isEmpty) {
        return NeoActionResult(
          executed: false,
          actionType: NeoDeviceActionType.gmeet,
          message:
              'I searched your contacts, but could not find anyone named "$resolvedPerson".',
        );
      }
      if (lookup.matches.length > 1) {
        final String listLabel = lookup.matches
            .map((NeoContactCandidate c) => c.displayName)
            .join(', ');
        return NeoActionResult(
          executed: false,
          actionType: NeoDeviceActionType.gmeet,
          needsDisambiguation: true,
          contactMatches: lookup.matches,
          pendingSelection: PendingContactSelection(
            actionType: NeoDeviceActionType.gmeet,
            queryName: resolvedPerson,
            matches: lookup.matches,
            originalPayload: params,
            sourceActionName: 'gmeet',
          ),
          message:
              'I found ${lookup.matches.length} contacts matching \'$resolvedPerson\': $listLabel. Which one would you like me to meet with?',
        );
      }
      resolvedPerson = lookup.matches.first.displayName;
    }

    final String rawUrl =
        _firstNonEmptyString(params, <String>[
          'url',
          'meet_url',
          'meeting_url',
          'link',
          'target',
        ]) ??
        'https://meet.google.com/new';

    final String normalizedUrl =
        rawUrl.startsWith('http://') || rawUrl.startsWith('https://')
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
        message: resolvedPerson != null
            ? 'Launching Google Meet for $resolvedPerson (${uri.toString()})...'
            : 'Launching Google Meet (${uri.toString()})...',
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
      final DateTime? parsedDate = dateStr != null
          ? DateTime.tryParse(dateStr)
          : null;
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

    start ??= DateTime(
      now.year,
      now.month,
      now.day,
      now.hour,
      0,
    ).add(const Duration(hours: 1));

    DateTime? end;
    final String? isoEnd = _firstNonEmptyString(params, <String>[
      'end_time',
      'end',
    ]);
    if (isoEnd != null) {
      end = DateTime.tryParse(isoEnd);
    }

    final dynamic durationVal = params['duration_minutes'];
    final int durationMinutes = durationVal is num && durationVal > 0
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

class _ExtractedCandidate {
  const _ExtractedCandidate({required this.dedupeKey, required this.candidate});

  final String dedupeKey;
  final NeoContactCandidate candidate;
}

class _DedupedCandidate {
  const _DedupedCandidate({
    required this.candidate,
    required this.hadEmoji,
    required this.isExactOrPrefix,
  });

  final NeoContactCandidate candidate;
  final bool hadEmoji;
  final bool isExactOrPrefix;
}

final neoActionHandlerProvider = Provider<NeoActionHandler>(
  (Ref ref) => NeoActionHandler(ref.watch(neoPermissionManagerProvider)),
);
