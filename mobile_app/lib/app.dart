import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/constants/neo_constants.dart';
import 'core/router/neo_router.dart';
import 'core/theme/neo_theme.dart';
import 'shared/providers/neo_providers.dart';

/// Root NEO application widget configuring Riverpod, GoRouter, and Light/Dark themes.
class NeoAiApp extends ConsumerWidget {
  const NeoAiApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final router = ref.watch(neoRouterProvider);
    final ThemeMode themeMode = ref.watch(themeModeProvider);

    return MaterialApp.router(
      title: NeoConstants.appFullName,
      debugShowCheckedModeBanner: false,
      theme: NeoTheme.lightTheme,
      darkTheme: NeoTheme.darkTheme,
      themeMode: themeMode,
      routerConfig: router,
    );
  }
}
