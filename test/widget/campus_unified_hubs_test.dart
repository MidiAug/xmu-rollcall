import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xmu_rollcall/app/chrome.dart';
import 'package:xmu_rollcall/core/theme/app_theme.dart';
import 'package:xmu_rollcall/features/campus/campus_tools_page.dart';
import 'package:xmu_rollcall/features/campus/hubs/campus_academic_hub_page.dart';
import 'package:xmu_rollcall/features/campus/hubs/campus_notices_hub_page.dart';
import 'package:xmu_rollcall/features/campus/hubs/campus_schedule_hub_page.dart';
import 'package:xmu_rollcall/features/campus/hubs/campus_study_hub_page.dart';
import 'package:xmu_rollcall/features/finance/finance_page.dart';
import 'package:xmu_rollcall/features/homework/homework_providers.dart';
import 'package:xmu_rollcall/features/student_affairs/student_affairs_page.dart';

import '../fixtures/preview_fonts.dart';

void main() {
  setUpAll(loadDesktopPreviewFonts);

  for (final width in [390.0, 1104.0]) {
    for (final dark in [false, true]) {
      testWidgets(
        'CampusToolsPage renders 4 unified hubs and direct campus tools cleanly at $width dark=$dark',
        (tester) async {
          tester.view.physicalSize = Size(width, 844);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);

          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                currentTeachingCoursesProvider.overrideWith(
                  (ref) async => const [],
                ),
              ],
              child: MaterialApp(
                theme: (dark ? AppTheme.dark() : AppTheme.light()).copyWith(
                  platform: width < 500
                      ? TargetPlatform.android
                      : TargetPlatform.windows,
                ),
                home: const Scaffold(body: CampusToolsPage()),
              ),
            ),
          );
          await tester.pumpAndSettle();

          for (final id in [
            'schedule-hub',
            'academic-hub',
            'study-hub',
            'notices-hub',
            'life-services',
            'finance',
            'classrooms',
            'shuttle',
            'campus-atlas',
            'logistics',
            'student-affairs',
          ]) {
            expect(find.byKey(ValueKey('tool-$id')), findsOneWidget);
          }

          if (width < 500) {
            expect(find.text('常用网站'), findsNothing);
            expect(find.byKey(const ValueKey('tool-campus-guides')), findsOneWidget);
            final lifeRect = tester.getRect(
              find.byKey(const ValueKey('tool-life-services')),
            );
            final financeRect = tester.getRect(
              find.byKey(const ValueKey('tool-finance')),
            );
            expect(lifeRect.width, greaterThan(financeRect.width * 1.5));
          } else {
            expect(find.text('常用网站'), findsOneWidget);
            expect(find.text('厦大指南'), findsOneWidget);
          }

          expect(tester.takeException(), isNull);
        },
      );
    }
  }

  testWidgets('unified hubs switch underline tabs and return cleanly', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1104, 840);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentTeachingCoursesProvider.overrideWith((ref) async => const []),
        ],
        child: MaterialApp(
          theme: AppTheme.light().copyWith(platform: TargetPlatform.windows),
          home: const Scaffold(body: CampusToolsPage()),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Schedule hub
    await tester.tap(find.text('日程与时间'));
    await tester.pumpAndSettle();
    expect(find.byType(CampusScheduleHubPage), findsOneWidget);
    await tester.tap(find.text('考试安排'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('学年校历'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('返回'));
    await tester.pumpAndSettle();

    // Academic hub
    await tester.tap(find.text('学业档案'));
    await tester.pumpAndSettle();
    expect(find.byType(CampusAcademicHubPage), findsOneWidget);
    await tester.tap(find.text('培养进度'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('学术讲座'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('返回'));
    await tester.pumpAndSettle();

    // Study hub
    await tester.tap(find.text('课程与资料'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(CampusStudyHubPage), findsOneWidget);
    await tester.tap(find.text('开源资料'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.byTooltip('返回'));
    await tester.pumpAndSettle();

    // Notices hub
    await tester.tap(find.text('通知与公告'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(CampusNoticesHubPage), findsOneWidget);
    await tester.tap(find.text('课程公告'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.byTooltip('返回'));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
  });

  testWidgets('FinancePage and StudentAffairsPage use SubpageScaffold', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: AppTheme.light(),
          home: const FinancePage(),
        ),
      ),
    );
    await tester.pump();
    expect(find.byType(SubpageScaffold), findsOneWidget);
    expect(find.byType(PageScaffold), findsNothing);

    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: AppTheme.light(),
          home: const StudentAffairsPage(),
        ),
      ),
    );
    await tester.pump();
    expect(find.byType(SubpageScaffold), findsOneWidget);
    expect(find.byType(PageScaffold), findsNothing);
  });
}
