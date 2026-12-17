import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../../core/routes/app_routes.dart';
import '../authentication/auth_service.dart';

/// Abstraction for lightweight key-value persistence of non-sensitive startup flags
/// (`hasCompletedOnboarding`, `isGuestMode`), keeping auth secrets in [SecureStorageService].
abstract class StartupPreferencesStore {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);
}

/// Default persistent store backed by `flutter_secure_storage` with graceful fallback.
class FlutterSecureStartupPreferencesStore implements StartupPreferencesStore {
  FlutterSecureStartupPreferencesStore({FlutterSecureStorage? storage})
      : _storage = storage ?? const FlutterSecureStorage();

  final FlutterSecureStorage _storage;
  static const Duration _storageTimeout = Duration(milliseconds: 200);

  @override
  Future<String?> read(String key) async {
    try {
      return await _storage.read(key: key).timeout(_storageTimeout);
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> write(String key, String value) async {
    try {
      await _storage.write(key: key, value: value).timeout(_storageTimeout);
    } catch (_) {
      // Ignore storage platform errors/timeouts in headless test environments.
    }
  }

  @override
  Future<void> delete(String key) async {
    try {
      await _storage.delete(key: key).timeout(_storageTimeout);
    } catch (_) {
      // Ignore storage platform errors/timeouts in headless test environments.
    }
  }
}

/// Deterministic in-memory preferences store intended for automated tests.
class InMemoryStartupPreferencesStore implements StartupPreferencesStore {
  final Map<String, String> _values = <String, String>{};

  @override
  Future<String?> read(String key) async => _values[key];

  @override
  Future<void> write(String key, String value) async {
    _values[key] = value;
  }

  @override
  Future<void> delete(String key) async {
    _values.remove(key);
  }
}

final startupPreferencesStoreProvider = Provider<StartupPreferencesStore>(
  (Ref ref) => FlutterSecureStartupPreferencesStore(),
);

/// Non-sensitive onboarding and guest session flags.
class StartupSessionState {
  const StartupSessionState({
    this.hasCompletedOnboarding = false,
    this.isGuestMode = false,
    this.isLoaded = false,
    this.startupNotice,
  });

  final bool hasCompletedOnboarding;
  final bool isGuestMode;
  final bool isLoaded;
  final String? startupNotice;

  StartupSessionState copyWith({
    bool? hasCompletedOnboarding,
    bool? isGuestMode,
    bool? isLoaded,
    String? startupNotice,
    bool clearNotice = false,
  }) {
    return StartupSessionState(
      hasCompletedOnboarding:
          hasCompletedOnboarding ?? this.hasCompletedOnboarding,
      isGuestMode: isGuestMode ?? this.isGuestMode,
      isLoaded: isLoaded ?? this.isLoaded,
      startupNotice: clearNotice ? null : (startupNotice ?? this.startupNotice),
    );
  }
}

/// Coordinates persistent first-launch detection, guest-mode state, and post-splash routing.
class StartupStateNotifier extends Notifier<StartupSessionState> {
  static const String onboardingCompletedKey = 'neo_has_completed_onboarding';
  static const String guestModeKey = 'neo_is_guest_mode';

  Future<void>? _loadFuture;

  @override
  StartupSessionState build() => const StartupSessionState();

  StartupPreferencesStore get _store =>
      ref.read(startupPreferencesStoreProvider);

  Future<StartupSessionState> ensureLoaded() async {
    if (state.isLoaded) {
      return state;
    }
    _loadFuture ??= _readFromStore();
    await _loadFuture;
    return state;
  }

  Future<void> _readFromStore() async {
    final String? rawOnboarding = await _store.read(onboardingCompletedKey);
    final String? rawGuest = await _store.read(guestModeKey);
    state = StartupSessionState(
      hasCompletedOnboarding: rawOnboarding == 'true',
      isGuestMode: rawGuest == 'true',
      isLoaded: true,
    );
  }

  Future<void> markOnboardingCompleted() async {
    await ensureLoaded();
    await _store.write(onboardingCompletedKey, 'true');
    state = state.copyWith(hasCompletedOnboarding: true, isLoaded: true);
  }

  Future<void> enterGuestMode() async {
    await ensureLoaded();
    state = state.copyWith(
      hasCompletedOnboarding: true,
      isGuestMode: true,
      isLoaded: true,
      clearNotice: true,
    );
    await Future.wait(<Future<void>>[
      _store.write(onboardingCompletedKey, 'true'),
      _store.write(guestModeKey, 'true'),
    ]);
  }

  Future<void> onAuthenticated() async {
    await ensureLoaded();
    state = state.copyWith(
      hasCompletedOnboarding: true,
      isGuestMode: false,
      isLoaded: true,
      clearNotice: true,
    );
    await Future.wait(<Future<void>>[
      _store.write(onboardingCompletedKey, 'true'),
      _store.write(guestModeKey, 'false'),
    ]);
  }

  Future<void> onSignedOut() async {
    await ensureLoaded();
    state = state.copyWith(
      hasCompletedOnboarding: true,
      isGuestMode: false,
      isLoaded: true,
      clearNotice: true,
    );
    await Future.wait(<Future<void>>[
      _store.write(onboardingCompletedKey, 'true'),
      _store.write(guestModeKey, 'false'),
    ]);
  }

  void clearNotice() {
    if (state.startupNotice != null) {
      state = state.copyWith(clearNotice: true);
    }
  }

  /// Resolves the next route after the Splash screen completes initialization:
  /// 1. First install (`!hasCompletedOnboarding`) -> Morph (2) -> Welcome (3)
  /// 2. Valid authenticated session -> ChatScreen (`/chat`)
  /// 3. Guest session (`isGuestMode`) -> Speak / Voice Orb (`/voice`)
  /// 4. Onboarding done, no valid session -> Login (`/login`)
  Future<String> resolvePostSplashRoute(
    AuthSessionValidationResult validation, {
    bool firstLaunchIncludesMorph = true,
  }) async {
    final StartupSessionState current = await ensureLoaded();

    if (!current.hasCompletedOnboarding) {
      state = current.copyWith(clearNotice: true);
      return firstLaunchIncludesMorph ? AppRoutes.morph : AppRoutes.welcome;
    }

    if (validation.status == SessionValidationStatus.authenticated) {
      await _store.write(guestModeKey, 'false');
      state = current.copyWith(isGuestMode: false, clearNotice: true);
      return AppRoutes.chat;
    }

    if (current.isGuestMode &&
        validation.status == SessionValidationStatus.unauthenticated) {
      state = current.copyWith(clearNotice: true);
      return AppRoutes.voiceOrb;
    }

    if (validation.status == SessionValidationStatus.expired ||
        validation.status == SessionValidationStatus.networkUnavailable) {
      await _store.write(guestModeKey, 'false');
      state = current.copyWith(
        isGuestMode: false,
        startupNotice: validation.message,
      );
      return AppRoutes.login;
    }

    state = current.copyWith(clearNotice: true);
    return AppRoutes.login;
  }
}

final startupStateProvider =
    NotifierProvider<StartupStateNotifier, StartupSessionState>(
  StartupStateNotifier.new,
);
