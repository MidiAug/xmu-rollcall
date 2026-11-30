import 'dart:async';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xmu_rollcall/features/auth/auth_controller.dart';
import 'package:xmu_rollcall/features/auth/auth_models.dart';
import 'package:xmu_rollcall/features/auth/auth_repository.dart';

class Repo extends Fake implements AuthRepository {
  Object? failure;
  Object? signInFailure;
  UserProfile? result;
  UserProfile? signInResult;
  UserProfile? cached;
  Completer<UserProfile?>? pending;
  Completer<UserProfile>? pendingSignIn;
  bool storedCookies = true;
  bool remembered = false;
  String? savedUser;
  String? savedPass;
  int signInCalls = 0;

  @override
  Future<bool> hasStoredCookies() async => storedCookies;
  @override
  Future<bool> remembersPassword() async => remembered;
  @override
  Future<String?> lastUsername() async => savedUser;
  @override
  Future<String?> savedPassword() async => savedPass;
  @override
  Future<UserProfile?> tryRestoreSession() async {
    if (failure != null) throw failure!;
    return pending?.future ?? result;
  }

  @override
  Future<UserProfile?> cachedProfile() async => cached;
  @override
  Future<UserProfile> signIn({
    required String username,
    required String password,
    bool rememberPassword = false,
  }) async {
    signInCalls++;
    if (signInFailure != null) throw signInFailure!;
    if (pendingSignIn != null) return pendingSignIn!.future;
    return (signInResult ?? result)!;
  }

  @override
  Future<void> signOut() async {}
}

void main() {
  test(
    'restored login triggers independent academic connection without another password login',
    () async {
      final repo = Repo()..result = const UserProfile(id: 1, name: 'Test');
      var restored = 0;
      final auth = AuthController(
        repo,
        afterRestore: (profile) async {
          restored = profile.id;
        },
      );
      await auth.bootstrap();
      expect(auth.state.isSignedIn, isTrue);
      expect(restored, 1);
      auth.dispose();
    },
  );
  test(
    'cached account is visible while network validation is pending',
    () async {
      final repo = Repo()
        ..cached = const UserProfile(id: 1, name: 'Test')
        ..pending = Completer<UserProfile?>();
      final auth = AuthController(repo);
      final pending = auth.bootstrap();
      await Future<void>.delayed(Duration.zero);
      expect(auth.state.isSignedIn, isTrue);
      repo.pending!.complete(null);
      await pending;
      expect(auth.state.status, AuthStatus.signedOut);
      auth.dispose();
    },
  );
  test(
    'network outage retains cached account and explicit retry message',
    () async {
      final repo = Repo()
        ..cached = const UserProfile(id: 1, name: 'Test')
        ..failure = DioException(
          requestOptions: RequestOptions(path: '/profile'),
          type: DioExceptionType.connectionError,
        );
      final auth = AuthController(repo);
      await auth.bootstrap();
      expect(auth.state.isSignedIn, isTrue);
      expect(auth.state.errorMessage, contains('网络'));
      repo.failure = null;
      repo.result = repo.cached;
      await auth.bootstrap();
      expect(auth.state.isSignedIn, isTrue);
      expect(auth.state.errorMessage, isNull);
      auth.dispose();
    },
  );
  test(
    'network outage without profile offers restore retry instead of logout',
    () async {
      final repo = Repo()..failure = StateError('offline');
      final auth = AuthController(repo);
      await auth.bootstrap();
      expect(auth.state.status, AuthStatus.restoreFailed);
      auth.dispose();
    },
  );
  test(
    'invalid restored session asks for login even with cached profile',
    () async {
      final repo = Repo()..cached = const UserProfile(id: 1, name: 'Test');
      final auth = AuthController(repo);
      await auth.bootstrap();
      expect(auth.state.status, AuthStatus.signedOut);
      auth.dispose();
    },
  );
  test('late restore cannot sign back in after logout', () async {
    final repo = Repo()..pending = Completer<UserProfile?>();
    final auth = AuthController(repo);
    final restore = auth.bootstrap();
    await Future<void>.delayed(Duration.zero);
    await auth.signOut();
    repo.pending!.complete(const UserProfile(id: 1, name: 'Test'));
    await restore;
    expect(auth.state.status, AuthStatus.signedOut);
    auth.dispose();
  });
  test(
    'academic sync neither delays nor revokes a successful TronClass sign-in',
    () async {
      final pending = Completer<void>();
      final repo = Repo()..result = const UserProfile(id: 1, name: 'Test');
      final auth = AuthController(
        repo,
        afterSignIn: (_, username, password) {
          expect(username, 'fake');
          expect(password, 'fake');
          return pending.future;
        },
      );
      await auth.signIn(username: 'fake', password: 'fake');
      expect(auth.state.isSignedIn, isTrue);
      pending.completeError(StateError('academic offline'));
      await Future<void>.delayed(Duration.zero);
      expect(auth.state.isSignedIn, isTrue);
      expect(auth.state.errorMessage, isNull);
      auth.dispose();
    },
  );
  test(
    'expired session silently re-logs in when password is remembered',
    () async {
      final repo = Repo()
        ..cached = const UserProfile(id: 1, name: 'Test')
        ..result = null
        ..signInResult = const UserProfile(id: 1, name: 'Test Fresh')
        ..remembered = true
        ..savedUser = '20260001'
        ..savedPass = 'secret';
      String? syncedUser;
      String? syncedPass;
      final auth = AuthController(
        repo,
        afterSignIn: (profile, username, password) async {
          syncedUser = username;
          syncedPass = password;
        },
      );
      await auth.bootstrap();
      expect(repo.signInCalls, 1);
      expect(auth.state.isSignedIn, isTrue);
      expect(auth.state.profile?.name, 'Test Fresh');
      expect(auth.state.errorMessage, isNull);
      expect(syncedUser, '20260001');
      expect(syncedPass, 'secret');
      auth.dispose();
    },
  );
  test(
    'missing cookies still silently re-log in when password is remembered',
    () async {
      final repo = Repo()
        ..storedCookies = false
        ..signInResult = const UserProfile(id: 1, name: 'Test Fresh')
        ..remembered = true
        ..savedUser = '20260001'
        ..savedPass = 'secret';
      final auth = AuthController(repo);
      await auth.bootstrap();
      expect(repo.signInCalls, 1);
      expect(auth.state.isSignedIn, isTrue);
      expect(auth.state.profile?.name, 'Test Fresh');
      auth.dispose();
    },
  );
  test(
    'failed silent re-login signs out with message and respects failure cooldown',
    () async {
      var now = DateTime(2026, 11, 30, 10, 0);
      final repo = Repo()
        ..cached = const UserProfile(id: 1, name: 'Test')
        ..result = null
        ..signInFailure = AuthException('需要验证码，请在统一认证中完成登录')
        ..remembered = true
        ..savedUser = '20260001'
        ..savedPass = 'secret';
      final auth = AuthController(
        repo,
        clock: () => now,
        silentReloginCooldown: const Duration(minutes: 5),
      );
      await auth.bootstrap();
      expect(repo.signInCalls, 1);
      expect(auth.state.status, AuthStatus.signedOut);
      expect(auth.state.errorMessage, '需要验证码，请在统一认证中完成登录');

      // Within cooldown: must not hammer IDS again.
      now = now.add(const Duration(minutes: 2));
      await auth.bootstrap();
      expect(repo.signInCalls, 1);
      expect(auth.state.status, AuthStatus.signedOut);

      // After cooldown expires: allowed to try once again.
      now = now.add(const Duration(minutes: 5));
      repo.signInFailure = null;
      repo.signInResult = const UserProfile(id: 1, name: 'Recovered');
      await auth.bootstrap();
      expect(repo.signInCalls, 2);
      expect(auth.state.isSignedIn, isTrue);
      expect(auth.state.profile?.name, 'Recovered');
      auth.dispose();
    },
  );
  test(
    'runtime expireSession deduplicates silent re-login and stays signed in',
    () async {
      final pendingSignIn = Completer<UserProfile>();
      final repo = Repo()
        ..result = const UserProfile(id: 1, name: 'Test')
        ..remembered = true
        ..savedUser = '20260001'
        ..savedPass = 'secret';
      final auth = AuthController(repo);
      await auth.bootstrap();
      expect(auth.state.isSignedIn, isTrue);

      repo.pendingSignIn = pendingSignIn;
      auth.expireSession();
      auth.expireSession(); // concurrent 401 should be deduplicated
      await Future<void>.delayed(Duration.zero);
      expect(repo.signInCalls, 1);
      expect(auth.state.isSignedIn, isTrue);

      pendingSignIn.complete(const UserProfile(id: 1, name: 'Refreshed'));
      await Future<void>.delayed(Duration.zero);
      expect(auth.state.isSignedIn, isTrue);
      expect(auth.state.profile?.name, 'Refreshed');
      auth.dispose();
    },
  );
}
