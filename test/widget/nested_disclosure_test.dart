import 'dart:ui' show SemanticsAction;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xmu_rollcall/app/chrome.dart';
import 'package:xmu_rollcall/core/theme/app_theme.dart';
import '../fixtures/desktop_ui_capture.dart';

void main() {
  initializeDesktopUiCapture();
  setUpAll(loadDesktopUiCaptureFonts);
  testWidgets(
    'three nested disclosures expand, scroll, collapse and reopen in a ListView',
    (tester) async {
      tester.view.physicalSize = const Size(420, 620);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final scrollController = ScrollController();
      addTearDown(scrollController.dispose);

      await tester.pumpWidget(
        MaterialApp(
          theme: desktopCaptureTheme(AppTheme.light()),
          home: Scaffold(
            body: Builder(
              builder: (context) => MediaQuery(
                data: MediaQuery.of(
                  context,
                ).copyWith(textScaler: TextScaler.linear(1.25)),
                child: ListView(
                  key: const ValueKey('nested-disclosure-list'),
                  controller: scrollController,
                  padding: const EdgeInsets.all(16),
                  children: [
                    const SettingsRow(
                      title: '列表起始行',
                      subtitle: '保留滚动视口中的普通设置行',
                    ),
                    AppDisclosure(
                      title: '第一级分类',
                      headerKey: const ValueKey('level-1-header'),
                      children: [
                        const SettingsRow(
                          title: '一级说明',
                          subtitle: '此行随父级内容自然增长',
                        ),
                        AppDisclosure(
                          title: '第二级分类',
                          headerKey: const ValueKey('level-2-header'),
                          children: [
                            const SettingsRow(
                              title: '二级说明',
                              subtitle: '嵌套分组中的设置行',
                            ),
                            AppDisclosure(
                              title: '第三级分类',
                              headerKey: const ValueKey('level-3-header'),
                              children: [
                                for (var index = 1; index <= 14; index++)
                                  SettingsRow(
                                    title: '末项课程 $index：较长的课程名称用于检查文字放大后的行高',
                                    subtitle:
                                        '培养要求说明会自然换行，不应被固定高度截断。第 $index 项',
                                  ),
                              ],
                            ),
                          ],
                        ),
                      ],
                    ),
                    const SettingsRow(title: '列表末尾行', subtitle: '位于展开分组之后'),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final collapsedExtent = scrollController.position.maxScrollExtent;

      await tester.tap(find.byKey(const ValueKey('level-1-header')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('level-2-header')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('level-3-header')));
      await tester.pumpAndSettle();

      expect(find.textContaining('末项课程 14'), findsOneWidget);
      expect(
        scrollController.position.maxScrollExtent,
        greaterThan(collapsedExtent),
      );
      await tester.drag(
        find.byKey(const ValueKey('nested-disclosure-list')),
        const Offset(0, -1800),
      );
      await tester.pumpAndSettle();
      final viewport = tester.getRect(
        find.byKey(const ValueKey('nested-disclosure-list')),
      );
      final lastRow = tester.getRect(find.textContaining('末项课程 14'));
      expect(scrollController.offset, greaterThan(0));
      expect(viewport.overlaps(lastRow), isTrue);
      expect(lastRow.bottom, lessThanOrEqualTo(viewport.bottom + 1));

      scrollController.jumpTo(0);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('level-3-header')));
      await tester.pumpAndSettle();
      expect(find.textContaining('末项课程 14'), findsNothing);
      await tester.tap(find.byKey(const ValueKey('level-3-header')));
      await tester.pumpAndSettle();
      expect(find.textContaining('末项课程 14'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('level-1-header')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('level-2-header')), findsNothing);
      await tester.tap(find.byKey(const ValueKey('level-1-header')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('level-2-header')), findsOneWidget);
      expect(find.byKey(const ValueKey('level-3-header')), findsNothing);
      await tester.tap(find.byKey(const ValueKey('level-2-header')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('level-3-header')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.textContaining('末项课程 14'));
      await tester.pumpAndSettle();
      expect(find.textContaining('末项课程 14').hitTestable(), findsOneWidget);

      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('childless disclosure is a static aligned leaf row', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(420, 620);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final semantics = tester.ensureSemantics();

    await tester.pumpWidget(
      MaterialApp(
        theme: desktopCaptureTheme(AppTheme.light()),
        home: Scaffold(
          body: ListView(
            children: const [
              AppDisclosure(
                title: '有子项的分支',
                headerKey: ValueKey('branch-header'),
                trailing: Text('已满足'),
                children: [SettingsRow(title: '分支内容')],
              ),
              AppDisclosure(
                title: '无子项的叶节点',
                headerKey: ValueKey('leaf-header'),
                trailing: Text('已满足'),
                children: [],
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final branchTitle = tester.getTopLeft(find.text('有子项的分支'));
    final leafTitle = tester.getTopLeft(find.text('无子项的叶节点'));
    expect(leafTitle.dx, branchTitle.dx);
    expect(
      tester.getSize(find.byKey(const ValueKey('leaf-header'))),
      tester.getSize(find.byKey(const ValueKey('branch-header'))),
    );
    expect(
      find.ancestor(
        of: find.text('无子项的叶节点'),
        matching: find.byType(FocusableActionDetector),
      ),
      findsNothing,
    );
    expect(
      tester
          .getSemantics(find.text('无子项的叶节点'))
          .getSemanticsData()
          .hasAction(SemanticsAction.tap),
      isFalse,
    );

    await tester.tap(find.byKey(const ValueKey('leaf-header')));
    await tester.pumpAndSettle();
    expect(find.text('无子项的叶节点'), findsOneWidget);
    expect(find.text('分支内容'), findsNothing);
    expect(tester.takeException(), isNull);
    semantics.dispose();
  });

  testWidgets('initiallyExpanded disclosure opens immediately and toggles', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: desktopCaptureTheme(AppTheme.light()),
        home: const Scaffold(
          body: AppDisclosure(
            title: '默认展开分组',
            headerKey: ValueKey('init-open-header'),
            initiallyExpanded: true,
            children: [SettingsRow(title: '分组细项')],
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('分组细项'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('init-open-header')));
    await tester.pumpAndSettle();
    expect(find.text('分组细项'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('init-open-header')));
    await tester.pumpAndSettle();
    expect(find.text('分组细项'), findsOneWidget);
  });
}
