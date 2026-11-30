import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:xmu_rollcall/app/providers.dart';
import 'package:xmu_rollcall/core/logging/app_log.dart';
import 'package:xmu_rollcall/features/auth/auth_models.dart';
import 'package:xmu_rollcall/features/auth/auth_repository.dart';

final authRepositoryProvider = Provider<AuthRepository>((ref) {
  return AuthRepository(
    http: ref.watch(tronHttpClientProvider),
    store: ref.watch(secureStoreProvider),
    identity: ref.watch(deviceIdentityProvider),
  );
});

class AuthController extends StateNotifier<AuthState> {
  AuthController(
    this._repo, {
    this.beforeSignOut,
    this.afterSignIn,
    this.afterRestore,
    DateTime Function()? clock,
    this.silentReloginCooldown = const Duration(minutes: 5),
  }) : _clock = clock ?? DateTime.now,
       super(const AuthState(status: AuthStatus.unknown));

  final AuthRepository _repo;
  final Future<void> Function()? beforeSignOut;
  final Future<void> Function(UserProfile)? afterRestore;
  final Future<void> Function(UserProfile, String, String)? afterSignIn;
  final DateTime Function() _clock;
  final Duration silentReloginCooldown;
  int _generation = 0;
  bool _canAutoRelogin = false;
  bool _silentReloginInFlight = false;
  DateTime? _lastSilentReloginFailureAt;

  bool isSignedInAs(int userId) =>
      mounted && state.isSignedIn && state.profile?.id == userId;

  bool _inSilentReloginCooldown() {
    final failedAt = _lastSilentReloginFailureAt;
    if (failedAt == null) return false;
    return _clock().difference(failedAt) < silentReloginCooldown;
  }

  Future<({String username, String password})?> _savedCredentials() async {
    try {
      final remember = await _repo.remembersPassword();
      if (!remember) return null;
      final username = (await _repo.lastUsername())?.trim();
      final password = await _repo.savedPassword();
      if (username == null ||
          username.isEmpty ||
          password == null ||
          password.isEmpty) {
        return null;
      }
      return (username: username, password: password);
    } catch (error) {
      AppLog.event(
        'auth.credentials.read_error',
        level: 'W',
        fields: {'errorType': error.runtimeType.toString()},
      );
      return null;
    }
  }

  void _notifyReloginSuccess(
    UserProfile profile, {
    required String username,
    required String password,
  }) {
    final syncSignIn = afterSignIn;
    if (syncSignIn != null) {
      unawaited(
        syncSignIn(profile, username, password).catchError((Object _) {}),
      );
      return;
    }
    final syncRestore = afterRestore;
    if (syncRestore != null) {
      unawaited(syncRestore(profile).catchError((Object _) {}));
    }
  }

  /// Attempts a single silent re-login using saved credentials when "remember
  /// password" is enabled. Returns `true` if state was handled (either signed
  /// back in, cancelled by a newer generation, or signed out with an error).
  Future<bool> _attemptSilentRelogin(
    int generation, {
    required String source,
    Stopwatch? watch,
  }) async {
    if (_inSilentReloginCooldown()) return false;
    final creds = await _savedCredentials();
    if (!mounted || generation != _generation) return true;
    if (creds == null) {
      _canAutoRelogin = false;
      return false;
    }
    _silentReloginInFlight = true;
    AppLog.event('auth.relogin.start', fields: {'source': source});
    try {
      final profile = await _repo.signIn(
        username: creds.username,
        password: creds.password,
        rememberPassword: true,
      );
      if (!mounted || generation != _generation) return true;
      _canAutoRelogin = true;
      _lastSilentReloginFailureAt = null;
      AppLog.event(
        'auth.relogin.ok',
        fields: {
          'source': source,
          'userId': profile.id,
          if (watch != null) 'elapsedMs': watch.elapsedMilliseconds,
        },
      );
      state = AuthState(status: AuthStatus.signedIn, profile: profile);
      _notifyReloginSuccess(
        profile,
        username: creds.username,
        password: creds.password,
      );
      return true;
    } catch (error, stack) {
      _lastSilentReloginFailureAt = _clock();
      AppLog.logAppError(
        error: error,
        stackTrace: stack,
        source: 'auth_relogin_$source',
      );
      if (!mounted || generation != _generation) return true;
      state = AuthState(
        status: AuthStatus.signedOut,
        errorMessage:
            error is AuthException ? error.message : '登录已失效，请重新登录',
      );
      return true;
    } finally {
      _silentReloginInFlight = false;
    }
  }

  Future<void> _expireWithSilentRelogin(int generation) async {
    final handled = await _attemptSilentRelogin(
      generation,
      source: 'runtime_expired',
    );
    if (!handled && mounted && generation == _generation) {
      state = const AuthState(
        status: AuthStatus.signedOut,
        errorMessage: '登录已失效，请重新登录',
      );
    }
  }

  Future<void> bootstrap() async {
    final generation = ++_generation;
    bool current() => mounted && generation == _generation;
    state = state.copyWith(
      status: state.isSignedIn ? AuthStatus.signedIn : AuthStatus.loading,
      clearError: true,
    );
    AppLog.event('auth.restore.start');
    final watch = Stopwatch()..start();
    UserProfile? cached;
    try {
      final hasCookie = await _repo.hasStoredCookies();
      if (!current()) return;
      if (!hasCookie) {
        final handled = await _attemptSilentRelogin(
          generation,
          source: 'bootstrap_no_cookie',
          watch: watch,
        );
        if (!handled && current()) {
          state = const AuthState(status: AuthStatus.signedOut);
        }
        return;
      }
      try {
        cached = await _repo.cachedProfile();
      } catch (error) {
        AppLog.event(
          'auth.cache.read_error',
          level: 'W',
          fields: {'errorType': error.runtimeType.toString()},
        );
      }
      if (!current()) return;
      if (cached != null) {
        state = AuthState(status: AuthStatus.signedIn, profile: cached);
        AppLog.event(
          'auth.restore.cached',
          fields: {'elapsedMs': watch.elapsedMilliseconds},
        );
      }
      final profile = await _repo.tryRestoreSession();
      if (!current()) return;
      if (profile != null) {
        _canAutoRelogin = (await _savedCredentials()) != null;
        if (!current()) return;
        AppLog.event(
          'auth.restore.ok',
          fields: {
            'userId': profile.id,
            'elapsedMs': watch.elapsedMilliseconds,
          },
        );
        state = AuthState(status: AuthStatus.signedIn, profile: profile);
        final sync = afterRestore;
        if (sync != null) {
          unawaited(sync(profile).catchError((Object _) {}));
        }
      } else {
        AppLog.event(
          'auth.restore.fail',
          level: 'W',
          fields: {'errorType': 'restore_failed', 'hasCookieBlob': hasCookie},
        );
        final handled = await _attemptSilentRelogin(
          generation,
          source: 'bootstrap_expired',
          watch: watch,
        );
        if (!handled && current()) {
          state = const AuthState(status: AuthStatus.signedOut);
        }
      }
    } catch (error, stack) {
      AppLog.logAppError(
        error: error,
        stackTrace: stack,
        source: 'auth_restore',
      );
      try {
        cached ??= await _repo.cachedProfile();
      } catch (_) {}
      if (!current()) return;
      state = AuthState(
        status: cached == null ? AuthStatus.restoreFailed : AuthStatus.signedIn,
        profile: cached,
        errorMessage: '暂时无法验证登录，请检查网络后重试',
      );
    }
  }

  void expireSession() {
    if (!state.isSignedIn || _silentReloginInFlight) return;
    if (!_canAutoRelogin || _inSilentReloginCooldown()) {
      _generation++;
      state = const AuthState(
        status: AuthStatus.signedOut,
        errorMessage: '登录已失效，请重新登录',
      );
      return;
    }
    final generation = ++_generation;
    unawaited(_expireWithSilentRelogin(generation));
  }

  Future<void> signIn({
    required String username,
    required String password,
    bool rememberPassword = false,
  }) async {
    final generation = ++_generation;
    // Keep signedOut while logging in so AdaptiveShell (and the login dialog
    // underlay) stay mounted. Dialog owns the busy UI via local state.
    state = state.copyWith(clearError: true);
    try {
      final profile = await _repo.signIn(
        username: username,
        password: password,
        rememberPassword: rememberPassword,
      );
      if (!mounted || generation != _generation) return;
      _canAutoRelogin = rememberPassword;
      _lastSilentReloginFailureAt = null;
      state = AuthState(status: AuthStatus.signedIn, profile: profile);
      final sync = afterSignIn;
      if (sync != null) {
        unawaited(sync(profile, username, password).catchError((Object _) {}));
      }
    } catch (e, stack) {
      AppLog.logAppError(error: e, stackTrace: stack, source: 'auth_sign_in');
      if (!mounted || generation != _generation) rethrow;
      state = AuthState(
        status: AuthStatus.signedOut,
        errorMessage: e is AuthException ? e.message : '登录失败，请检查网络后重试',
      );
      rethrow;
    }
  }

  Future<void> signOut() async {
    final generation = ++_generation;
    _canAutoRelogin = false;
    _lastSilentReloginFailureAt = null;
    try {
      try {
        await beforeSignOut?.call();
      } catch (error, stack) {
        AppLog.logAppError(
          error: error,
          stackTrace: stack,
          source: 'auth_before_sign_out',
        );
      }
      try {
        await _repo.signOut();
      } catch (error, stack) {
        AppLog.logAppError(
          error: error,
          stackTrace: stack,
          source: 'auth_sign_out',
        );
      }
    } finally {
      // Disk mirrors kept (R-35 S2); memory cleared via [sessionLifecycleProvider].
      if (mounted && generation == _generation) {
        state = const AuthState(status: AuthStatus.signedOut);
      }
    }
  }
}

final authControllerProvider = StateNotifierProvider<AuthController, AuthState>(
  (ref) => AuthController(ref.watch(authRepositoryProvider)),
);
