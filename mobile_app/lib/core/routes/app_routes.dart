import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../features/authentication/presentation/login_screen.dart';
import '../../features/authentication/presentation/signup_screen.dart';
import '../../features/chat/presentation/chat_screen.dart';
import '../../features/profile/presentation/personal_info_screen.dart';
import '../../features/splash/presentation/morph_dark_screen.dart';
import '../../features/splash/presentation/splash_amber_screen.dart';
import '../../features/splash/presentation/welcome_dark_screen.dart';
import '../../features/voice_assistant/presentation/voice_orb_screen.dart';
import '../constants/neo_constants.dart';

/// Centralized GoRouter paths for the Stitch NEO AI screens.
class AppRoutes {
  AppRoutes._();

  static const String splashAmber = '/splash';
  static const String morph = '/morph';
  static const String welcome = '/welcome';
  static const String voiceOrb = '/voice';
  static const String login = '/login';
  static const String signup = '/signup';
  static const String chat = '/chat';
  static const String profile = '/profile';
}

final appRouterProvider = Provider<GoRouter>((Ref ref) {
  bool splashVisitedOnLaunch = false;
  return GoRouter(
    initialLocation: AppRoutes.splashAmber,
    redirect: (BuildContext context, GoRouterState state) {
      if (!splashVisitedOnLaunch) {
        if (state.matchedLocation != AppRoutes.splashAmber) {
          return AppRoutes.splashAmber;
        }
        splashVisitedOnLaunch = true;
      }
      return null;
    },
    routes: <RouteBase>[
      GoRoute(
        path: AppRoutes.splashAmber,
        pageBuilder: (BuildContext context, GoRouterState state) =>
            _fadePage(state, const SplashAmberScreen()),
      ),
      GoRoute(
        path: AppRoutes.morph,
        pageBuilder: (BuildContext context, GoRouterState state) => _fadePage(
          state,
          const MorphDarkScreen(),
          transitionDuration: const Duration(milliseconds: 550),
          curve: Curves.easeInOutCubic,
        ),
      ),
      GoRoute(
        path: AppRoutes.welcome,
        pageBuilder: (BuildContext context, GoRouterState state) =>
            _fadePage(state, const WelcomeDarkScreen()),
      ),
      GoRoute(
        path: AppRoutes.voiceOrb,
        pageBuilder: (BuildContext context, GoRouterState state) =>
            _fadePage(state, const VoiceOrbScreen()),
      ),
      GoRoute(
        path: AppRoutes.login,
        pageBuilder: (BuildContext context, GoRouterState state) =>
            _fadePage(state, const LoginScreen()),
      ),
      GoRoute(
        path: AppRoutes.signup,
        pageBuilder: (BuildContext context, GoRouterState state) =>
            _fadePage(state, const SignUpScreen()),
      ),
      GoRoute(
        path: AppRoutes.chat,
        pageBuilder: (BuildContext context, GoRouterState state) =>
            _fadePage(state, const ChatScreen()),
      ),
      GoRoute(
        path: AppRoutes.profile,
        pageBuilder: (BuildContext context, GoRouterState state) =>
            _fadePage(state, const PersonalInfoScreen()),
      ),
    ],
  );
});

CustomTransitionPage<void> _fadePage(
  GoRouterState state,
  Widget child, {
  Duration transitionDuration = const Duration(milliseconds: 280),
  Curve curve = Curves.easeOutCubic,
}) {
  return CustomTransitionPage<void>(
    key: state.pageKey,
    transitionDuration: transitionDuration,
    reverseTransitionDuration: NeoConstants.surfaceExitDuration,
    child: child,
    transitionsBuilder: (
      BuildContext context,
      Animation<double> animation,
      Animation<double> secondaryAnimation,
      Widget child,
    ) {
      final CurvedAnimation ease = CurvedAnimation(
        parent: animation,
        curve: curve,
      );
      return FadeTransition(
        opacity: ease,
        child: ScaleTransition(
          scale: Tween<double>(begin: 0.985, end: 1.0).animate(ease),
          child: child,
        ),
      );
    },
  );
}
