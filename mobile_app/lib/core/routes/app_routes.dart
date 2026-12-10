import 'package:flutter/material.dart';

import '../../providers/app_state_provider.dart';
import '../../screens/shell/app_shell.dart';
import '../../screens/splash/splash_screen.dart';

/// Centralized route names and smooth transitions for NEO AI.
class AppRoutes {
  AppRoutes._();

  static const String splash = '/';
  static const String shell = '/home';

  static Route<dynamic> onGenerateRoute(
    RouteSettings settings,
    AppStateController controller, {
    bool autoCheckHealth = true,
  }) {
    switch (settings.name) {
      case shell:
        return PageRouteBuilder<void>(
          settings: settings,
          transitionDuration: const Duration(milliseconds: 350),
          pageBuilder: (
            BuildContext context,
            Animation<double> animation,
            Animation<double> secondaryAnimation,
          ) {
            return FadeTransition(
              opacity: animation,
              child: AppShell(
                controller: controller,
                autoCheckHealth: autoCheckHealth,
              ),
            );
          },
        );
      case splash:
      default:
        return MaterialPageRoute<void>(
          settings: settings,
          builder: (_) => const SplashScreen(),
        );
    }
  }
}
