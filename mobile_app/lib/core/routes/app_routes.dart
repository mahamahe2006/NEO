import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../features/authentication/presentation/login_screen.dart';
import '../../features/authentication/presentation/signup_screen.dart';
import '../../features/chat/presentation/chat_screen.dart';
import '../../features/health_schedule/presentation/smart_health_schedule_screen.dart';
import '../../features/profile/presentation/personal_info_screen.dart';
import '../../features/splash/presentation/launch_reveal_screen.dart';
import '../../features/splash/presentation/morph_dark_screen.dart';
import '../../features/splash/presentation/splash_amber_screen.dart';
import '../../features/splash/presentation/welcome_dark_screen.dart';
import '../../features/voice_assistant/presentation/voice_orb_screen.dart';
import '../../services/authentication/auth_service.dart';
import '../../shared/widgets/neo_motion.dart';

/// Centralized GoRouter paths for the Stitch NEO AI screens.
class AppRoutes {
  AppRoutes._();

  static const String launchReveal = '/launch';
  static const String splashAmber = '/splash';
  static const String morph = '/morph';
  static const String welcome = '/welcome';
  static const String voiceOrb = '/voice';
  static const String login = '/login';
  static const String signup = '/signup';
  static const String chat = '/chat';
  static const String profile = '/profile';
  static const String healthSchedule = '/health-schedule';
}

final appRouterProvider = Provider<GoRouter>((Ref ref) {
  bool launchRevealVisitedOnBoot = false;
  return GoRouter(
    initialLocation: AppRoutes.launchReveal,
    redirect: (BuildContext context, GoRouterState state) {
      if (!launchRevealVisitedOnBoot) {
        if (state.matchedLocation != AppRoutes.launchReveal) {
          return AppRoutes.launchReveal;
        }
        launchRevealVisitedOnBoot = true;
      } else if (state.matchedLocation == AppRoutes.profile) {
        final AuthSession auth = ref.read(authSessionProvider);
        if (!auth.isRestoring && !auth.isAuthenticated) {
          return AppRoutes.login;
        }
      }
      return null;
    },
    routes: <RouteBase>[
      GoRoute(
        path: AppRoutes.launchReveal,
        pageBuilder: (BuildContext context, GoRouterState state) =>
            _neoPage(state, const LaunchRevealScreen(), useSlide: false),
      ),
      GoRoute(
        path: AppRoutes.splashAmber,
        pageBuilder: (BuildContext context, GoRouterState state) => _neoPage(
          state,
          const SplashAmberScreen(),
          useSlide: false,
          transitionDuration: const Duration(milliseconds: 320),
          curve: NeoMotion.entranceCurve,
        ),
      ),
      GoRoute(
        path: AppRoutes.morph,
        pageBuilder: (BuildContext context, GoRouterState state) => _neoPage(
          state,
          const MorphDarkScreen(),
          useSlide: false,
        ),
      ),
      GoRoute(
        path: AppRoutes.welcome,
        pageBuilder: (BuildContext context, GoRouterState state) => _neoPage(
          state,
          const WelcomeDarkScreen(),
          useSlide: false,
          transitionDuration: const Duration(milliseconds: 340),
          curve: NeoMotion.entranceCurve,
        ),
      ),
      GoRoute(
        path: AppRoutes.voiceOrb,
        pageBuilder: (BuildContext context, GoRouterState state) =>
            _neoPage(state, const VoiceOrbScreen()),
      ),
      GoRoute(
        path: AppRoutes.login,
        pageBuilder: (BuildContext context, GoRouterState state) =>
            _neoPage(state, const LoginScreen()),
      ),
      GoRoute(
        path: AppRoutes.signup,
        pageBuilder: (BuildContext context, GoRouterState state) =>
            _neoPage(state, const SignUpScreen()),
      ),
      GoRoute(
        path: AppRoutes.chat,
        pageBuilder: (BuildContext context, GoRouterState state) => _neoPage(
          state,
          const ChatScreen(),
          useSlide: false,
          transitionDuration: const Duration(milliseconds: 340),
          curve: NeoMotion.entranceCurve,
        ),
      ),
      GoRoute(
        path: AppRoutes.profile,
        pageBuilder: (BuildContext context, GoRouterState state) =>
            _neoPage(state, const PersonalInfoScreen()),
      ),
      GoRoute(
        path: AppRoutes.healthSchedule,
        pageBuilder: (BuildContext context, GoRouterState state) =>
            _neoPage(state, const SmartHealthScheduleScreen()),
      ),
    ],
  );
});

CustomTransitionPage<void> _neoPage(
  GoRouterState state,
  Widget child, {
  bool useSlide = true,
  Duration transitionDuration = NeoMotion.routeEnter,
  Curve curve = NeoMotion.screenCurve,
}) {
  return CustomTransitionPage<void>(
    key: state.pageKey,
    transitionDuration: transitionDuration,
    reverseTransitionDuration: NeoMotion.routeExit,
    child: child,
    transitionsBuilder: (
      BuildContext context,
      Animation<double> animation,
      Animation<double> secondaryAnimation,
      Widget child,
    ) {
      if (MediaQuery.disableAnimationsOf(context)) {
        return child;
      }
      final CurvedAnimation ease = CurvedAnimation(
        parent: animation,
        curve: curve,
        reverseCurve: NeoMotion.exitCurve,
      );
      final Widget faded = FadeTransition(opacity: ease, child: child);
      if (!useSlide) {
        return faded;
      }
      return SlideTransition(
        position: Tween<Offset>(
          begin: const Offset(NeoMotion.routeSlideFraction, 0),
          end: Offset.zero,
        ).animate(ease),
        child: faded,
      );
    },
  );
}
