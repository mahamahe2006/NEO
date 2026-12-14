import 'package:flutter/material.dart';
import 'package:flutter_contacts/flutter_contacts.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:permission_handler/permission_handler.dart';

import 'package:neo_ai/core/theme/neo_theme.dart';
import 'package:neo_ai/features/splash/presentation/morph_dark_screen.dart';
import 'package:neo_ai/services/neo_action_handler.dart';
import 'package:neo_ai/services/neo_permission_manager.dart';

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  NeoPermissionManager buildManager({
    Map<Permission, PermissionStatus> initial =
        const <Permission, PermissionStatus>{},
    int? Function()? onBatchCount,
  }) {
    final Map<Permission, PermissionStatus> store =
        Map<Permission, PermissionStatus>.from(initial);
    return NeoPermissionManager(
      overrideSupportedPlatform: true,
      requestBatch: (List<Permission> perms) async {
        onBatchCount?.call();
        return <Permission, PermissionStatus>{
          for (final Permission p in perms)
            p: store[p] ?? PermissionStatus.granted,
        };
      },
      readStatus: (Permission p) async => store[p] ?? PermissionStatus.denied,
      requestSingle: (Permission p) async =>
          store[p] ?? PermissionStatus.denied,
      openSettings: () async => true,
    );
  }

  group('NeoPermissionManager', () {
    test('requests all NEO permissions together once and builds summary',
        () async {
      int batchCalls = 0;
      final NeoPermissionManager manager = buildManager(
        initial: <Permission, PermissionStatus>{
          Permission.microphone: PermissionStatus.granted,
          Permission.contacts: PermissionStatus.granted,
          Permission.calendarFullAccess: PermissionStatus.denied,
          Permission.notification: PermissionStatus.permanentlyDenied,
          Permission.phone: PermissionStatus.granted,
        },
        onBatchCount: () => ++batchCalls,
      );

      final NeoPermissionSummary first =
          await manager.ensureStartupPermissionsRequested();
      final NeoPermissionSummary second =
          await manager.ensureStartupPermissionsRequested();

      expect(batchCalls, 1);
      expect(identical(first, second), isTrue);
      expect(first.microphoneGranted, isTrue);
      expect(first.contactsGranted, isTrue);
      expect(first.calendarGranted, isFalse);
      expect(first.notificationsGranted, isFalse);
      expect(first.allCoreGranted, isFalse);
      expect(
        first.permanentlyDeniedPermissions,
        contains(Permission.notification),
      );
    });

    test('handles permanently denied checks cleanly without crashing', () async {
      final NeoPermissionManager manager = buildManager(
        initial: <Permission, PermissionStatus>{
          Permission.contacts: PermissionStatus.permanentlyDenied,
        },
      );

      final NeoPermissionCheckResult res = await manager.ensurePermission(
        Permission.contacts,
        featureLabel: 'Contacts',
      );
      expect(res.granted, isFalse);
      expect(res.permanentlyDenied, isTrue);
      expect(res.message, contains('permanently denied'));
    });
  });

  group('NeoActionHandler (model-agnostic device automation)', () {
    test('parses JSON, markdown fences, and inline ACTION tags uniformly',
        () async {
      final NeoPermissionManager manager = buildManager();
      final NeoActionHandler handler = NeoActionHandler(
        manager,
        overrideAndroidPlatform: true,
      );

      expect(
        handler.parseActionJson('{"action": "gmeet"}'),
        <String, dynamic>{'action': 'gmeet'},
      );
      expect(
        handler.parseActionJson('```json\n{"intent": "alarm", "time": "06:30"}\n```'),
        <String, dynamic>{'intent': 'alarm', 'time': '06:30'},
      );
      expect(
        handler.parseActionJson(
          'Sure! [[ACTION:{"name": "meeting", "title": "Standup"}]]',
        ),
        <String, dynamic>{'name': 'meeting', 'title': 'Standup'},
      );
    });

    test('call resolves contact name on-device and fires ACTION_CALL when allowed',
        () async {
      String? launchedAction;
      String? launchedData;

      final NeoPermissionManager manager = buildManager(
        initial: <Permission, PermissionStatus>{
          Permission.contacts: PermissionStatus.granted,
          Permission.phone: PermissionStatus.granted,
        },
      );
      final NeoActionHandler handler = NeoActionHandler(
        manager,
        overrideAndroidPlatform: true,
        contactsLoader: () async => <Contact>[
          Contact(
            id: '1',
            displayName: 'Amma',
            phones: <Phone>[Phone('+91 98765 43210')],
          ),
        ],
        intentLauncher: ({
          required String action,
          String? data,
          String? type,
          Map<String, dynamic>? arguments,
        }) async {
          launchedAction = action;
          launchedData = data;
          return true;
        },
      );

      final NeoActionResult res = await handler.executeFromRaw(
        '{"action": "call", "target": "Amma"}',
      );

      expect(res.executed, isTrue);
      expect(launchedAction, 'android.intent.action.CALL');
      expect(launchedData, 'tel:+919876543210');
      expect(res.resolvedTarget, '+919876543210');
    });

    test('call falls back to tel: Dialer if CALL_PHONE permission is denied',
        () async {
      Uri? launchedUri;
      final NeoPermissionManager manager = buildManager(
        initial: <Permission, PermissionStatus>{
          Permission.contacts: PermissionStatus.granted,
          Permission.phone: PermissionStatus.denied,
        },
      );
      final NeoActionHandler handler = NeoActionHandler(
        manager,
        overrideAndroidPlatform: true,
        contactsLoader: () async => <Contact>[
          Contact(
            id: '2',
            displayName: 'Ravi',
            phones: <Phone>[Phone('9123456780')],
          ),
        ],
        uriLauncher: (Uri uri) async {
          launchedUri = uri;
          return true;
        },
      );

      final NeoActionResult res = await handler.executeFromRaw(
        '{"action": "call", "target": "Ravi"}',
      );

      expect(res.executed, isTrue);
      expect(res.fallbackUsed, isTrue);
      expect(res.permissionDenied, isTrue);
      expect(launchedUri, Uri(scheme: 'tel', path: '9123456780'));
    });

    test('call returns graceful fallback when Contacts permission is denied',
        () async {
      final NeoPermissionManager manager = buildManager(
        initial: <Permission, PermissionStatus>{
          Permission.contacts: PermissionStatus.permanentlyDenied,
        },
      );
      final NeoActionHandler handler = NeoActionHandler(
        manager,
        overrideAndroidPlatform: true,
      );

      final NeoActionResult res = await handler.executeFromRaw(
        '{"action": "call", "target": "Amma"}',
      );

      expect(res.executed, isFalse);
      expect(res.permissionDenied, isTrue);
      expect(res.requiresAppSettings, isTrue);
    });

    test('alarm parses AM/PM time and launches Android Clock SET_ALARM intent',
        () async {
      String? launchedAction;
      Map<String, dynamic>? launchedArgs;
      final NeoActionHandler handler = NeoActionHandler(
        buildManager(),
        overrideAndroidPlatform: true,
        intentLauncher: ({
          required String action,
          String? data,
          String? type,
          Map<String, dynamic>? arguments,
        }) async {
          launchedAction = action;
          launchedArgs = arguments;
          return true;
        },
      );

      final NeoActionResult res = await handler.executeFromRaw(
        '{"action": "alarm", "time": "6:30 PM", "message": "Gym"}',
      );

      expect(res.executed, isTrue);
      expect(launchedAction, 'android.intent.action.SET_ALARM');
      expect(launchedArgs?['android.intent.extra.alarm.HOUR'], 18);
      expect(launchedArgs?['android.intent.extra.alarm.MINUTES'], 30);
      expect(launchedArgs?['android.intent.extra.alarm.MESSAGE'], 'Gym');
    });

    test('reminder & meeting check calendar permission and fire Calendar INSERT',
        () async {
      String? launchedAction;
      Map<String, dynamic>? launchedArgs;
      final NeoActionHandler handler = NeoActionHandler(
        buildManager(
          initial: <Permission, PermissionStatus>{
            Permission.calendarFullAccess: PermissionStatus.granted,
          },
        ),
        overrideAndroidPlatform: true,
        intentLauncher: ({
          required String action,
          String? data,
          String? type,
          Map<String, dynamic>? arguments,
        }) async {
          launchedAction = action;
          launchedArgs = arguments;
          return true;
        },
      );

      final NeoActionResult res = await handler.executeFromRaw(
        '{"action": "meeting", "title": "Project Sync", "date": "2026-12-15", "time": "10:00 AM"}',
      );

      expect(res.executed, isTrue);
      expect(launchedAction, 'android.intent.action.INSERT');
      expect(launchedArgs?['title'], 'Project Sync');

      final NeoActionHandler deniedHandler = NeoActionHandler(
        buildManager(
          initial: <Permission, PermissionStatus>{
            Permission.calendarFullAccess: PermissionStatus.denied,
          },
        ),
        overrideAndroidPlatform: true,
      );
      final NeoActionResult deniedRes = await deniedHandler.executeFromRaw(
        '{"action": "reminder", "title": "Take meds"}',
      );
      expect(deniedRes.executed, isFalse);
      expect(deniedRes.permissionDenied, isTrue);
    });

    test('gmeet defaults to meet.google.com/new and launches external URI',
        () async {
      Uri? launchedUri;
      final NeoActionHandler handler = NeoActionHandler(
        buildManager(),
        overrideAndroidPlatform: true,
        uriLauncher: (Uri uri) async {
          launchedUri = uri;
          return true;
        },
      );

      final NeoActionResult res =
          await handler.executeFromRaw('{"action": "gmeet"}');

      expect(res.executed, isTrue);
      expect(launchedUri.toString(), 'https://meet.google.com/new');
    });
  });

  testWidgets('MorphDarkScreen triggers startup permission prompt once after splash',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(420, 884);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    int batchCount = 0;
    final NeoPermissionManager fakeManager = buildManager(
      onBatchCount: () => ++batchCount,
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          neoPermissionManagerProvider.overrideWithValue(fakeManager),
        ],
        child: MaterialApp(
          theme: NeoTheme.lightTheme,
          darkTheme: NeoTheme.darkTheme,
          themeMode: ThemeMode.dark,
          home: const MorphDarkScreen(),
        ),
      ),
    );

    await tester.pump(const Duration(milliseconds: 100));
    expect(batchCount, 1);
  });
}
