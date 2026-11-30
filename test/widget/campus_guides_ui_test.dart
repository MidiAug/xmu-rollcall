import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xmu_rollcall/core/theme/app_theme.dart';
import 'package:xmu_rollcall/features/browser/browser_preferences.dart';
import 'package:xmu_rollcall/features/campus/campus_guides_page.dart';
import 'package:xmu_rollcall/features/campus/campus_knowledge.dart';
import '../fixtures/desktop_ui_capture.dart';

void main() {
  initializeDesktopUiCapture();
  setUpAll(loadDesktopUiCaptureFonts);

  testWidgets('guides v2 desktop browsing, rail actions, and related navigation', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      WebsiteOpenModeController.key: WebsiteOpenMode.systemBrowser.name,
    });
    tester.view.physicalSize = const Size(1104, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final opened = <Uri>[];

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          websiteExternalLauncherProvider.overrideWithValue((url) async {
            opened.add(url);
            return true;
          }),
        ],
        child: MaterialApp(
          theme: desktopCaptureTheme(
            AppTheme.light().copyWith(platform: TargetPlatform.windows),
          ),
          builder: (_, child) => RepaintBoundary(
            key: const ValueKey('desktop-ui-capture'),
            child: child!,
          ),
          home: const CampusGuidesPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await captureDesktopUi(tester, 'guides-v2-home-1104-light');

    // Open topic page (no redundant per-row glyphs)
    await tester.tap(find.text('账号与网络'));
    await tester.pumpAndSettle();
    expect(find.byType(CampusGuideTopicPage), findsOneWidget);
    await captureDesktopUi(tester, 'guides-v2-topic-1104-light');

    // Open 3-fact + quick-link article (校园网与密码)
    await tester.tap(find.text('校园网与密码'));
    await tester.pumpAndSettle();
    expect(find.byType(CampusGuidePage), findsOneWidget);
    expect(find.text('也可以查'), findsOneWidget);
    expect(find.text('快捷入口'), findsOneWidget);
    await captureDesktopUi(tester, 'guides-v2-article-network-1104-light');

    // Navigate via lightweight related rail
    await tester.tap(find.text('校外访问与 VPN'));
    await tester.pumpAndSettle();
    expect(find.text('校外访问与 VPN'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    // Open source disclosure and verify right-aligned original link
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('guide-source-disclosure')),
      240,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('guide-source-disclosure')));
    await tester.pumpAndSettle();
    expect(find.textContaining('核对日期'), findsOneWidget);
    final original = find.byKey(const ValueKey('guide-original-link'));
    await tester.ensureVisible(original);
    await tester.pumpAndSettle();
    await tester.tap(original);
    await tester.pumpAndSettle();
    expect(opened.last.host, 'inc.xmu.edu.cn');

    // Back to home and open Campus Card via shortcut
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.tap(find.text('补办校园卡'));
    await tester.pumpAndSettle();
    await captureDesktopUi(tester, 'guides-v2-article-card-1104-light');
    await tester.tap(find.text('补办实体校园卡'));
    await tester.pumpAndSettle();
    expect(opened.last.path, '/info/1191/5911.htm');

    // Back to home and open Library Seat via shortcut (Penpot A/B/C comparison)
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.tap(find.text('预约自习座位'));
    await tester.pumpAndSettle();
    await captureDesktopUi(tester, 'guides-v2-article-library-1104-light');
    expect(tester.takeException(), isNull);
  });

  for (final dark in [false, true]) {
    testWidgets('guides v2 mobile 390px and desktop dark render cleanly $dark', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({});
      final width = dark ? 1104.0 : 390.0;
      tester.view.physicalSize = Size(width, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final guide = campusGuides.singleWhere(
        (e) => e.id == (dark ? 'network' : 'card'),
      );
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: desktopCaptureTheme(
              (dark ? AppTheme.dark() : AppTheme.light()).copyWith(
                platform: dark ? TargetPlatform.windows : TargetPlatform.android,
              ),
            ),
            builder: (_, child) => RepaintBoundary(
              key: const ValueKey('desktop-ui-capture'),
              child: child!,
            ),
            home: CampusGuidePage(guide: guide),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await captureDesktopUi(
        tester,
        dark
            ? 'guides-v2-article-network-1104-dark'
            : 'guides-v2-article-card-390-light',
      );
      expect(tester.takeException(), isNull);
    });
  }

  for (final kind in CampusGuideKind.values) {
    testWidgets('guides v2 $kind readable at 320px with 1.4x text scale', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({});
      tester.view.physicalSize = const Size(320, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final guide = campusGuides.firstWhere((e) => e.kind == kind);
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: desktopCaptureTheme(
              AppTheme.light().copyWith(platform: TargetPlatform.android),
            ),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: const TextScaler.linear(1.4)),
              child: child!,
            ),
            home: CampusGuidePage(guide: guide),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  }
}
