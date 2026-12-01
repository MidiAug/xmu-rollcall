import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xmu_rollcall/app/app_toast.dart';
import 'package:xmu_rollcall/app/chrome.dart';
import 'package:xmu_rollcall/core/theme/app_theme.dart';
import 'package:xmu_rollcall/core/theme/app_tokens.dart';
import 'package:xmu_rollcall/features/agenda/agenda_models.dart';
import 'package:xmu_rollcall/features/agenda/agenda_nudge_bar.dart';
import 'package:xmu_rollcall/features/agenda/agenda_page.dart';
import 'package:xmu_rollcall/features/agenda/agenda_providers.dart';

import '../fixtures/preview_fonts.dart';

void main() {
  setUpAll(loadDesktopPreviewFonts);

  final fixedNow = DateTime(2026, 11, 30, 9, 0);
  final sampleItems = [
    AgendaItem(
      id: 'class:1',
      title: '编译原理',
      subtitle: '第3-4节 王教授',
      location: '海韵教学楼 302',
      startAt: DateTime(2026, 11, 30, 10, 10),
      endAt: DateTime(2026, 11, 30, 11, 50),
      kind: AgendaItemKind.classSession,
    ),
    AgendaItem(
      id: 'hw:1',
      title: '词法分析器实验',
      subtitle: '编译原理',
      startAt: DateTime(2026, 11, 30, 23, 59),
      kind: AgendaItemKind.homeworkDue,
      urgent: true,
    ),
    AgendaItem(
      id: 'exam:1',
      title: '计算机组成原理',
      subtitle: '期末考试 闭卷',
      location: '联兴楼 201 08号座',
      startAt: DateTime(2026, 12, 2, 9, 0),
      endAt: DateTime(2026, 12, 2, 11, 0),
      kind: AgendaItemKind.exam,
      urgent: true,
    ),
  ];

  Future<void> pumpAgendaPage(
    WidgetTester tester, {
    required Size size,
    required ThemeData theme,
    List<AgendaItem>? items,
    Future<void> Function(String ics)? onCopyIcs,
    Future<void> Function(String ics, String filename)? onExportIcs,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(AppToast.dismiss);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          agendaNowProvider.overrideWithValue(() => fixedNow),
          agendaItemsProvider.overrideWith((ref) async => items ?? sampleItems),
        ],
        child: MaterialApp(
          theme: theme,
          home: AppDensityScope(
            child: AgendaPage(
              onCopyIcs: onCopyIcs,
              onExportIcs: onExportIcs,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  group('AgendaPage layout and interactions', () {
    testWidgets('renders wide two-column workbench, filters, and exports ICS', (
      tester,
    ) async {
      String? copiedIcs;
      String? exportedIcs;
      String? exportedFilename;

      await pumpAgendaPage(
        tester,
        size: const Size(1200, 800),
        theme: AppTheme.light().copyWith(platform: TargetPlatform.windows),
        onCopyIcs: (ics) async => copiedIcs = ics,
        onExportIcs: (ics, name) async {
          exportedIcs = ics;
          exportedFilename = name;
        },
      );

      expect(tester.takeException(), isNull);
      expect(find.text('日程中枢'), findsOneWidget);
      expect(find.text('近期倒计时'), findsOneWidget);
      expect(find.text('系统日历导出'), findsOneWidget);
      expect(find.text('编译原理'), findsAtLeastNWidgets(1));
      expect(find.text('词法分析器实验'), findsOneWidget);
      expect(find.text('计算机组成原理'), findsOneWidget);

      // Verify two-column layout: countdown card sits to the right of filter bar
      // and top-aligns with the first timeline card.
      final filterRect = tester.getRect(
        find.byType(AppSegmentedControl<AgendaFilter>),
      );
      final countdownHeadingRect = tester.getRect(find.text('近期倒计时'));
      expect(countdownHeadingRect.left, greaterThan(filterRect.left + 200));

      final timelinePanelRect = tester.getRect(find.byType(Panel).first);
      final countdownCardRect = tester.getRect(
        find.byType(AppGlassSurface).first,
      );
      expect(
        (timelinePanelRect.top - countdownCardRect.top).abs(),
        lessThan(1.0),
      );

      // Switch filter to 考试 and verify only exam item stays visible in timeline.
      await tester.tap(
        find.descendant(
          of: find.byType(AppSegmentedControl<AgendaFilter>),
          matching: find.text('考试'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('词法分析器实验'), findsNothing);
      expect(find.text('计算机组成原理'), findsOneWidget);

      // Trigger Copy ICS and Export ICS on filtered exam list.
      await tester.tap(find.text('复制 ICS 文本'));
      await tester.pumpAndSettle();
      expect(copiedIcs, isNotNull);
      expect(copiedIcs, contains('BEGIN:VCALENDAR'));
      expect(copiedIcs, contains('SUMMARY:计算机组成原理'));
      expect(copiedIcs, isNot(contains('SUMMARY:词法分析器实验')));

      await tester.tap(find.text('保存为 .ics 文件'));
      await tester.pumpAndSettle();
      expect(exportedIcs, contains('SUMMARY:计算机组成原理'));
      expect(exportedFilename, 'xmu-agenda-20261130.ics');

      // Advance past toast auto-dismiss timer cleanly.
      AppToast.dismiss();
      await tester.pumpAndSettle();
    });

    testWidgets('renders 390px narrow mobile dark mode with zero overflow', (
      tester,
    ) async {
      await pumpAgendaPage(
        tester,
        size: const Size(390, 844),
        theme: AppTheme.dark().copyWith(platform: TargetPlatform.iOS),
      );

      expect(tester.takeException(), isNull);
      expect(find.text('日程中枢'), findsOneWidget);
      expect(find.text('近期倒计时'), findsOneWidget);
      expect(find.text('词法分析器实验'), findsOneWidget);

      // Scroll down to export panel and verify no overflow.
      await tester.drag(find.byType(ListView), const Offset(0, -400));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('系统日历导出'), findsOneWidget);
    });

    testWidgets(
      'shows ongoing badge during active class and hides category pill when filtered',
      (tester) async {
        final ongoingItems = [
          AgendaItem(
            id: 'class:ongoing',
            title: '正在上的课程',
            subtitle: '第1-2节 张老师',
            location: '海韵 101',
            startAt: fixedNow.subtract(const Duration(minutes: 15)),
            endAt: fixedNow.add(const Duration(minutes: 30)),
            kind: AgendaItemKind.classSession,
          ),
          AgendaItem(
            id: 'class:upcoming',
            title: '即将开始的课程',
            subtitle: '第3-4节 李老师',
            location: '海韵 202',
            startAt: fixedNow.add(const Duration(hours: 2)),
            endAt: fixedNow.add(const Duration(hours: 3, minutes: 40)),
            kind: AgendaItemKind.classSession,
          ),
        ];

        await pumpAgendaPage(
          tester,
          size: const Size(1200, 800),
          theme: AppTheme.light().copyWith(platform: TargetPlatform.windows),
          items: ongoingItems,
        );

        expect(find.text('进行中'), findsOneWidget);
        expect(
          find.descendant(
            of: find.byType(Panel),
            matching: find.text('课程'),
          ),
          findsOneWidget,
        );

        await tester.tap(
          find.descendant(
            of: find.byType(AppSegmentedControl<AgendaFilter>),
            matching: find.text('课程'),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('进行中'), findsOneWidget);
        expect(
          find.descendant(
            of: find.byType(Panel),
            matching: find.text('课程'),
          ),
          findsNothing,
        );
      },
    );
  });

  group('AgendaNudgeBar', () {
    testWidgets('renders SizedBox.shrink when no urgent nudges exist', (
      tester,
    ) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            agendaNudgesProvider.overrideWith((ref) => const []),
          ],
          child: MaterialApp(
            theme: AppTheme.light(),
            home: const Scaffold(body: AgendaNudgeBar()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(AppGlassSurface), findsNothing);
      expect(tester.getSize(find.byType(AgendaNudgeBar)), Size.zero);
    });

    testWidgets('renders R25 capsule when nudges exist and handles tap', (
      tester,
    ) async {
      var tapped = false;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            agendaNudgesProvider.overrideWith(
              (ref) => [
                AgendaNudge(
                  id: 'n1',
                  title: '词法分析器实验',
                  detail: '5小时后截止',
                  kind: AgendaItemKind.homeworkDue,
                  urgent: true,
                  dueAt: fixedNow.add(const Duration(hours: 5)),
                ),
                AgendaNudge(
                  id: 'n2',
                  title: '计算机组成原理 考试',
                  detail: '2天后开始',
                  kind: AgendaItemKind.exam,
                  urgent: false,
                  dueAt: fixedNow.add(const Duration(days: 2)),
                ),
              ],
            ),
          ],
          child: MaterialApp(
            theme: AppTheme.light(),
            home: Scaffold(
              body: Padding(
                padding: const EdgeInsets.all(16),
                child: AgendaNudgeBar(onTap: () => tapped = true),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('词法分析器实验'), findsOneWidget);
      expect(find.text('5小时后截止'), findsOneWidget);
      expect(find.text('+1'), findsOneWidget);

      await tester.tap(find.byType(AgendaNudgeBar));
      await tester.pumpAndSettle();
      expect(tapped, isTrue);
    });
  });
}
