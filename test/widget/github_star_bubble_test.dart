import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xmu_rollcall/app/providers.dart';
import 'package:xmu_rollcall/core/storage/secure_store.dart';
import 'package:xmu_rollcall/core/theme/app_theme.dart';
import 'package:xmu_rollcall/core/theme/app_tokens.dart';
import 'package:xmu_rollcall/features/github_auth/github_auth_controller.dart';
import 'package:xmu_rollcall/features/github_auth/github_auth_service.dart';
import 'package:xmu_rollcall/features/github_auth/github_star_bubble.dart';

import '../fixtures/preview_fonts.dart';

class _FakeGithubAuthService extends GithubAuthService {
  _FakeGithubAuthService({required this.initiallyStarred});

  bool initiallyStarred;
  int starCalls = 0;

  @override
  Future<bool> checkProjectStarred(String token) async => initiallyStarred;

  @override
  Future<void> starProject(String token) async {
    starCalls += 1;
    initiallyStarred = true;
  }
}

Widget _wrap({
  required SecureStore store,
  required GithubAuthService service,
}) => ProviderScope(
  overrides: [
    secureStoreProvider.overrideWithValue(store),
    githubAuthServiceProvider.overrideWithValue(service),
  ],
  child: MaterialApp(
    theme: AppTheme.light(),
    home: const AppDensityScope(
      child: Scaffold(
        body: Center(child: GithubStarBubble()),
      ),
    ),
  ),
);

void main() {
  setUpAll(loadDesktopPreviewFonts);

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  testWidgets('hides bubble when user already starred the repository', (
    tester,
  ) async {
    final store = SecureStore.memory({
      SecureStore.keyGithubAccessToken: 'tok_1',
      SecureStore.keyGithubLogin: 'starred-user',
    });
    final service = _FakeGithubAuthService(initiallyStarred: true);

    await tester.pumpWidget(_wrap(store: store, service: service));
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey('github-star-bubble-visible')),
      findsNothing,
    );
  });

  testWidgets('shows subtle bubble for unstarred user and stars in one tap', (
    tester,
  ) async {
    final store = SecureStore.memory({
      SecureStore.keyGithubAccessToken: 'tok_2',
      SecureStore.keyGithubLogin: 'new-user',
    });
    final service = _FakeGithubAuthService(initiallyStarred: false);

    await tester.pumpWidget(_wrap(store: store, service: service));
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey('github-star-bubble-visible')),
      findsOneWidget,
    );
    expect(find.textContaining('点个 Star'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('github-star-bubble-star-btn')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    expect(service.starCalls, 1);
    expect(find.text('已点 Star，感谢你的支持'), findsOneWidget);

    // Bubble fades away automatically after confirmation delay.
    await tester.pump(const Duration(milliseconds: 1700));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('github-star-bubble-visible')),
      findsNothing,
    );
  });

  testWidgets('dismisses bubble immediately when user taps close', (
    tester,
  ) async {
    final store = SecureStore.memory({
      SecureStore.keyGithubAccessToken: 'tok_3',
      SecureStore.keyGithubLogin: 'quiet-user',
    });
    final service = _FakeGithubAuthService(initiallyStarred: false);

    await tester.pumpWidget(_wrap(store: store, service: service));
    await tester.pumpAndSettle();

    await tester.tap(
      find.byKey(const ValueKey('github-star-bubble-close-btn')),
    );
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey('github-star-bubble-visible')),
      findsNothing,
    );
  });
}
