import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xmu_rollcall/app/providers.dart';
import 'package:xmu_rollcall/core/storage/secure_store.dart';

import 'github_auth_service.dart';

const _starBubbleDismissedKey = 'github_auth_prefs_v1_star_dismissed';

final githubAuthServiceProvider = Provider<GithubAuthService>(
  (ref) => GithubAuthService(),
);

@immutable
class GithubAuthState {
  const GithubAuthState({
    this.token,
    this.login,
    this.avatarUrl,
    this.hasStarred,
    this.starBubbleDismissed = false,
    this.justStarred = false,
    this.busy = false,
    this.starring = false,
    this.error,
  });

  final String? token;
  final String? login;
  final String? avatarUrl;

  /// `true` = already starred `MidiAug/xmu-rollcall`, `false` = not yet starred,
  /// `null` = not checked yet.
  final bool? hasStarred;
  final bool starBubbleDismissed;
  final bool justStarred;
  final bool busy;
  final bool starring;
  final String? error;

  bool get isBound =>
      token != null && token!.isNotEmpty && login != null && login!.isNotEmpty;

  /// Only show the subtle Star nudge bubble to bound users who have NOT yet
  /// starred the repo (and haven't dismissed it), or briefly after starring.
  bool get shouldShowStarBubble =>
      isBound && ((hasStarred == false && !starBubbleDismissed) || justStarred);

  GithubAuthState copyWith({
    String? token,
    String? login,
    String? avatarUrl,
    bool? hasStarred,
    bool? starBubbleDismissed,
    bool? justStarred,
    bool? busy,
    bool? starring,
    String? error,
    bool clearError = false,
    bool clearStarred = false,
  }) => GithubAuthState(
    token: token ?? this.token,
    login: login ?? this.login,
    avatarUrl: avatarUrl ?? this.avatarUrl,
    hasStarred: clearStarred ? null : (hasStarred ?? this.hasStarred),
    starBubbleDismissed: starBubbleDismissed ?? this.starBubbleDismissed,
    justStarred: justStarred ?? this.justStarred,
    busy: busy ?? this.busy,
    starring: starring ?? this.starring,
    error: clearError ? null : (error ?? this.error),
  );
}

final githubAuthControllerProvider =
    StateNotifierProvider<GithubAuthController, GithubAuthState>(
      (ref) => GithubAuthController(ref),
    );

class GithubAuthController extends StateNotifier<GithubAuthState> {
  GithubAuthController(this._ref) : super(const GithubAuthState()) {
    unawaited(_restore());
  }

  final Ref _ref;
  Timer? _justStarredTimer;

  @override
  void dispose() {
    _justStarredTimer?.cancel();
    super.dispose();
  }

  Future<void> _restore() async {
    final store = _ref.read(secureStoreProvider);
    final prefs = await SharedPreferences.getInstance();
    final token = await store.read(SecureStore.keyGithubAccessToken);
    final login = await store.read(SecureStore.keyGithubLogin);
    final avatarUrl = await store.read(SecureStore.keyGithubAvatarUrl);
    final dismissed = prefs.getBool(_starBubbleDismissedKey) ?? false;
    if (!mounted) return;
    if (token == null || token.isEmpty || login == null || login.isEmpty) {
      state = GithubAuthState(starBubbleDismissed: dismissed);
      return;
    }
    state = GithubAuthState(
      token: token,
      login: login,
      avatarUrl: avatarUrl,
      starBubbleDismissed: dismissed,
    );
    unawaited(_refreshStarStatus(token));
  }

  Future<void> _refreshStarStatus(String token) async {
    try {
      final starred = await _ref
          .read(githubAuthServiceProvider)
          .checkProjectStarred(token);
      if (!mounted || state.token != token) return;
      state = state.copyWith(hasStarred: starred);
    } catch (_) {
      // Non-fatal: keep `hasStarred` null so we never nag on network failure.
    }
  }

  /// Authorizes via system browser (PKCE + loopback callback on desktop).
  Future<bool> bindWithBrowser() async {
    if (state.busy) return false;
    state = state.copyWith(busy: true, clearError: true);
    try {
      final account = await _ref
          .read(githubAuthServiceProvider)
          .authorizeViaBrowser();
      await _persistAccount(account);
      return true;
    } catch (e) {
      if (mounted) {
        state = state.copyWith(busy: false, error: e.toString());
      }
      return false;
    }
  }

  /// Fallback binding via a user-supplied GitHub Personal Access Token.
  Future<bool> bindWithPersonalToken(String rawToken) async {
    if (state.busy) return false;
    state = state.copyWith(busy: true, clearError: true);
    try {
      final account = await _ref
          .read(githubAuthServiceProvider)
          .verifyAccessToken(rawToken);
      await _persistAccount(account);
      return true;
    } catch (e) {
      if (mounted) {
        state = state.copyWith(busy: false, error: e.toString());
      }
      return false;
    }
  }

  Future<void> _persistAccount(GithubAccountInfo account) async {
    final store = _ref.read(secureStoreProvider);
    await store.write(SecureStore.keyGithubAccessToken, account.token);
    await store.write(SecureStore.keyGithubLogin, account.login);
    if (account.avatarUrl != null && account.avatarUrl!.isNotEmpty) {
      await store.write(SecureStore.keyGithubAvatarUrl, account.avatarUrl!);
    }
    // Reset dismissed state on fresh binding so non-starred users see the bubble once.
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_starBubbleDismissedKey, false);

    if (!mounted) return;
    state = GithubAuthState(
      token: account.token,
      login: account.login,
      avatarUrl: account.avatarUrl,
      starBubbleDismissed: false,
      busy: false,
    );
    await _refreshStarStatus(account.token);
  }

  /// One-tap Star action triggered directly from the floating bubble or bind dialog.
  Future<bool> starProjectNow() async {
    final token = state.token;
    if (token == null || token.isEmpty || state.starring) return false;
    state = state.copyWith(starring: true, clearError: true);
    try {
      await _ref.read(githubAuthServiceProvider).starProject(token);
      if (!mounted) return true;
      state = state.copyWith(
        hasStarred: true,
        starring: false,
        justStarred: true,
      );
      _justStarredTimer?.cancel();
      _justStarredTimer = Timer(const Duration(milliseconds: 1600), () {
        if (mounted) {
          state = state.copyWith(justStarred: false);
        }
      });
      return true;
    } catch (e) {
      if (mounted) {
        state = state.copyWith(starring: false, error: e.toString());
      }
      return false;
    }
  }

  Future<void> dismissStarBubble() async {
    state = state.copyWith(starBubbleDismissed: true, justStarred: false);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_starBubbleDismissedKey, true);
  }

  Future<void> unbind() async {
    _justStarredTimer?.cancel();
    final store = _ref.read(secureStoreProvider);
    await store.deleteAll(const [
      SecureStore.keyGithubAccessToken,
      SecureStore.keyGithubLogin,
      SecureStore.keyGithubAvatarUrl,
    ]);
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_starBubbleDismissedKey);
    if (!mounted) return;
    state = const GithubAuthState();
  }
}
