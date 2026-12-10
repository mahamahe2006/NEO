import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/constants/neo_constants.dart';
import 'core/routes/app_routes.dart';
import 'core/theme/neo_theme.dart';
import 'core/theme/theme_provider.dart';

/// Root NEO AI application configured dark-first with Obsidian Amber theme and GoRouter.
class NeoAiApp extends ConsumerWidget {
  const NeoAiApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final router = ref.watch(appRouterProvider);
    final ThemeMode themeMode = ref.watch(themeModeProvider);

    return MaterialApp.router(
      title: NeoConstants.appName,
      debugShowCheckedModeBanner: false,
      theme: NeoTheme.lightTheme,
      darkTheme: NeoTheme.darkTheme,
      themeMode: themeMode,
      routerConfig: router,
    );
  }
}
