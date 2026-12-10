import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../features/auth/auth_screens.dart';
import '../../features/automations/automation_center_screen.dart';
import '../../features/automations/automation_history_screen.dart';
import '../../features/calendar/calendar_screen.dart';
import '../../features/chat/chat_screen.dart';
import '../../features/health/health_screen.dart';
import '../../features/history/history_screen.dart';
import '../../features/home/home_screen.dart';
import '../../features/onboarding/onboarding_screen.dart';
import '../../features/profile/profile_screen.dart';
import '../../features/search/smart_search_screen.dart';
import '../../features/shell/neo_app_shell.dart';
import '../../features/splash/splash_screen.dart';
import '../../features/voice/voice_screen.dart';

/// Named GoRouter paths for NEO.
class NeoRoutes {
  NeoRoutes._();

  static const String splash = '/splash';
  static const String onboarding = '/onboarding';
  static const String login = '/auth/login';
  static const String register = '/auth/register';
  static const String forgotPassword = '/auth/forgot-password';
  static const String home = '/home';
  static const String search = '/search';
  static const String automations = '/automations';
  static const String history = '/history';
  static const String profile = '/profile';
  static const String chat = '/chat';
  static const String voice = '/voice';
  static const String automationHistory = '/automation-history';
  static const String calendar = '/calendar';
  static const String health = '/health';
}

final neoRouterProvider = Provider<GoRouter>((Ref ref) {
  return GoRouter(
    initialLocation: NeoRoutes.splash,
    routes: <RouteBase>[
      GoRoute(
        path: NeoRoutes.splash,
        builder: (BuildContext context, GoRouterState state) =>
            const SplashScreen(),
      ),
      GoRoute(
        path: NeoRoutes.onboarding,
        pageBuilder: (BuildContext context, GoRouterState state) =>
            _fadeTransitionPage(state, const OnboardingScreen()),
      ),
      GoRoute(
        path: NeoRoutes.login,
        pageBuilder: (BuildContext context, GoRouterState state) =>
            _fadeTransitionPage(state, const LoginScreen()),
      ),
      GoRoute(
        path: NeoRoutes.register,
        builder: (BuildContext context, GoRouterState state) =>
            const RegisterScreen(),
      ),
      GoRoute(
        path: NeoRoutes.forgotPassword,
        builder: (BuildContext context, GoRouterState state) =>
            const ForgotPasswordScreen(),
      ),
      StatefulShellRoute.indexedStack(
        builder: (
          BuildContext context,
          GoRouterState state,
          StatefulNavigationShell navigationShell,
        ) {
          return NeoAppShell(navigationShell: navigationShell);
        },
        branches: <StatefulShellBranch>[
          StatefulShellBranch(
            routes: <RouteBase>[
              GoRoute(
                path: NeoRoutes.home,
                builder: (BuildContext context, GoRouterState state) =>
                    const HomeScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: <RouteBase>[
              GoRoute(
                path: NeoRoutes.search,
                builder: (BuildContext context, GoRouterState state) =>
                    const SmartSearchScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: <RouteBase>[
              GoRoute(
                path: NeoRoutes.automations,
                builder: (BuildContext context, GoRouterState state) =>
                    const AutomationCenterScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: <RouteBase>[
              GoRoute(
                path: NeoRoutes.history,
                builder: (BuildContext context, GoRouterState state) =>
                    const HistoryScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: <RouteBase>[
              GoRoute(
                path: NeoRoutes.profile,
                builder: (BuildContext context, GoRouterState state) =>
                    const ProfileScreen(),
              ),
            ],
          ),
        ],
      ),
      GoRoute(
        path: NeoRoutes.chat,
        builder: (BuildContext context, GoRouterState state) =>
            const ChatScreen(),
      ),
      GoRoute(
        path: NeoRoutes.voice,
        builder: (BuildContext context, GoRouterState state) =>
            const VoiceScreen(),
      ),
      GoRoute(
        path: NeoRoutes.automationHistory,
        builder: (BuildContext context, GoRouterState state) =>
            const AutomationHistoryScreen(),
      ),
      GoRoute(
        path: NeoRoutes.calendar,
        builder: (BuildContext context, GoRouterState state) =>
            const CalendarScreen(),
      ),
      GoRoute(
        path: NeoRoutes.health,
        builder: (BuildContext context, GoRouterState state) =>
            const HealthScreen(),
      ),
    ],
  );
});

CustomTransitionPage<void> _fadeTransitionPage(
  GoRouterState state,
  Widget child,
) {
  return CustomTransitionPage<void>(
    key: state.pageKey,
    transitionDuration: const Duration(milliseconds: 280),
    child: child,
    transitionsBuilder: (
      BuildContext context,
      Animation<double> animation,
      Animation<double> secondaryAnimation,
      Widget child,
    ) {
      return FadeTransition(opacity: animation, child: child);
    },
  );
}
