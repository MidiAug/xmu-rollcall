import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xmu_rollcall/app/providers.dart';
import 'package:xmu_rollcall/app/chrome.dart';
import 'package:xmu_rollcall/core/storage/secure_store.dart';
import 'package:xmu_rollcall/core/theme/app_theme.dart';
import 'package:xmu_rollcall/features/academic/academic_progress_provider.dart';
import 'package:xmu_rollcall/features/academic/academic_progress_page.dart';
import 'package:xmu_rollcall/features/auth/auth_controller.dart';
import 'package:xmu_rollcall/features/auth/auth_models.dart';
import 'package:xmu_rollcall/features/auth/auth_repository.dart';
import 'package:xmu_rollcall/features/browser/browser_preferences.dart';
import 'package:xmu_rollcall/features/campus/campus_guides_page.dart';
import 'package:xmu_rollcall/features/campus/campus_knowledge.dart';
import 'package:xmu_rollcall/features/campus/campus_search_index.dart';
import 'package:xmu_rollcall/features/campus/campus_search_page.dart';
import 'package:xmu_rollcall/features/campus/campus_summary_providers.dart';
import 'package:xmu_rollcall/features/campus/campus_tools_page.dart';
import 'package:xmu_rollcall/features/homework/homework_providers.dart';
import '../fixtures/desktop_ui_capture.dart';

class _Repo extends Fake implements AuthRepository {}

class _Auth extends AuthController {
  _Auth() : super(_Repo()) {
    state = const AuthState(
      status: AuthStatus.signedIn,
      profile: UserProfile(id: 1, name: 'fixture'),
    );
  }
}

class _Progress extends AcademicProgressNotifier {
  _Progress(this.graduate);
  final bool graduate;
  @override
  Future<AcademicProgressSnapshot> build() async => AcademicProgressSnapshot(
    graduate: graduate,
    fetchedAt: DateTime(2026, 11, 24, 20),
    credits: [
      if (graduate)
        const AcademicCreditProgress(
          title: '课程学分总计',
          requiredCredits: 20,
          completedCredits: 15,
        ),
      AcademicCreditProgress(
        title: graduate ? '学分总计' : '测试学院较长专业名称的主修培养方案',
        requiredCredits: graduate ? 30 : 160,
        completedCredits: graduate ? 21 : 122.5,
        selectedCredits: graduate ? null : 18,
      ),
    ],
    modules: graduate
        ? const []
        : const [
            AcademicProgressModule(
              id: 'professional',
              parentId: '-1',
              title: '专业课程',
              requiredCredits: 48,
              completedCredits: 36,
              planIndex: 0,
              satisfied: false,
            ),
            AcademicProgressModule(
              id: 'professional-required',
              parentId: 'professional',
              title: '专业课程必修',
              requiredCredits: 48,
              completedCredits: 36,
              planIndex: 0,
              satisfied: false,
            ),
            AcademicProgressModule(
              id: 'professional-deep',
              parentId: 'professional-required',
              title: '专业方向课程',
              requiredCredits: 24,
              completedCredits: 12,
              planIndex: 0,
              satisfied: false,
            ),
            AcademicProgressModule(
              id: 'professional-final',
              parentId: 'professional-deep',
              title: '培养方案末级分类',
              requiredCredits: 12,
              completedCredits: 6,
              planIndex: 0,
              satisfied: false,
            ),
            AcademicProgressModule(
              id: 'professional-core',
              parentId: 'professional-required',
              title: '专业核心课程',
              requiredCredits: 24,
              completedCredits: 24,
              planIndex: 0,
              satisfied: true,
            ),
            AcademicProgressModule(
              id: 'practice',
              parentId: '-1',
              title: '实践教学',
              requiredCredits: 6,
              completedCredits: 4,
              planIndex: 0,
              satisfied: false,
            ),
            AcademicProgressModule(
              id: 'practice-only',
              parentId: 'practice',
              title: '实践教学必修',
              requiredCredits: 6,
              completedCredits: 4,
              planIndex: 0,
              satisfied: false,
            ),
            AcademicProgressModule(
              id: 'pe',
              parentId: '-1',
              title: '体育与美育',
              requiredCredits: 2,
              completedCredits: 2,
              planIndex: 0,
              satisfied: false,
              requiredCourses: 2,
              completedCourses: 1,
            ),
            AcademicProgressModule(
              id: 'general',
              parentId: '-1',
              title: '通识教育课程',
              requiredCredits: 11,
              completedCredits: 11,
              planIndex: 0,
              satisfied: true,
            ),
            AcademicProgressModule(
              id: 'general-child',
              parentId: 'general',
              title: '全校通识课程',
              requiredCredits: 10,
              completedCredits: 10,
              planIndex: 0,
              satisfied: true,
            ),
          ],
    courses: graduate
        ? const [
            AcademicProgressCourse(
              code: 'fixture',
              title: '较长名称的必选培养课程与环节示例',
              category: '专业基础课程',
              credits: 3,
              studyState: '否',
            ),
          ]
        : const [],
  );
}

void main() {
  initializeDesktopUiCapture();
  setUpAll(loadDesktopUiCaptureFonts);
  test(
    'search indexes full guide text, aliases and multiword queries with source scope',
    () {
      expect(campusGuides.map((e) => e.id).toSet().length, campusGuides.length);
      expect(campusGuides, hasLength(36));
      for (final guide in campusGuides) {
        expect(Uri.parse(guide.sourceUrl).scheme, 'https');
        expect(guide.audience, isNotEmpty);
        expect(guide.checkedAt, isNotEmpty);
        expect(campusSearchGuides.any((e) => e.title == guide.title), true);
        for (final link in guide.links) {
          final uri = Uri.parse(link.url);
          // 校内电子凭证验证通道当前仅开放 HTTP。
          final allowedSchemes = uri.host == 'dzpz.xmu.edu.cn'
              ? const ['http', 'https']
              : const ['https'];
          expect(uri.scheme, isIn(allowedSchemes), reason: link.url);
        }
      }
      for (final query in [
        '怎么预约图书馆座位',
        '补办校园卡',
        '宿舍报修',
        '校外 VPN',
        '培养方案 学分',
        '宿舍 电费',
        '正版 软件',
        '转专业',
        '毕业去向',
        '电子证明',
      ]) {
        expect(
          campusSearchGuides.where(
            (e) => campusSearchMatches(query, '${e.title} ${e.keywords}'),
          ),
          isNotEmpty,
          reason: query,
        );
      }
      expect(
        campusGuides.singleWhere((e) => e.id == 'community-wiki').community,
        true,
      );
      expect(
        campusGuides.singleWhere((e) => e.id == 'xiangan-bus').audience,
        contains('教职工'),
      );
    },
  );

  for (final width in [390.0, 1104.0]) {
    for (final dark in [false, true]) {
      testWidgets(
        'tool route to progress and guides search/source/back $width $dark',
        (tester) async {
          SharedPreferences.setMockInitialValues({
            WebsiteOpenModeController.key: WebsiteOpenMode.systemBrowser.name,
          });
          tester.view.physicalSize = Size(width, 844);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);
          final opened = <Uri>[];
          final container = ProviderContainer(
            overrides: [
              secureStoreProvider.overrideWithValue(SecureStore.memory()),
              authControllerProvider.overrideWith((ref) => _Auth()),
              currentTeachingCoursesProvider.overrideWith((ref) async => []),
              campusCachedDataProvider.overrideWith(
                (ref) async => const CampusCachedData(),
              ),
              academicProgressProvider.overrideWith(() => _Progress(dark)),
              websiteExternalLauncherProvider.overrideWithValue((url) async {
                opened.add(url);
                return true;
              }),
            ],
          );
          addTearDown(container.dispose);
          await tester.pumpWidget(
            UncontrolledProviderScope(
              container: container,
              child: MaterialApp(
                theme: desktopCaptureTheme(
                  (dark ? AppTheme.dark() : AppTheme.light()).copyWith(
                    platform: width < 500
                        ? TargetPlatform.android
                        : TargetPlatform.windows,
                  ),
                ),
                builder: (_, child) => RepaintBoundary(
                  key: const ValueKey('desktop-ui-capture'),
                  child: child!,
                ),
                home: const CampusToolsPage(),
              ),
            ),
          );
          await tester.pumpAndSettle();
          await tester.ensureVisible(find.text('学业档案'));
          await tester.tap(find.text('学业档案'));
          await tester.pumpAndSettle();
          await tester.tap(find.text('培养进度'));
          await tester.pumpAndSettle();
          expect(find.byType(AcademicProgressPage), findsOneWidget);
          expect(find.text('尚缺学分'), findsOneWidget);
          await captureDesktopUi(tester, 'progress-$width-$dark');
          if (!dark) {
            // Default view is flat pending gaps with concrete credit/course gaps.
            expect(find.text('培养方案末级分类'), findsOneWidget);
            expect(find.text('差 6 学分'), findsOneWidget);
            expect(find.text('实践教学'), findsOneWidget);
            expect(find.text('差 2 学分'), findsOneWidget);
            expect(find.text('体育与美育'), findsOneWidget);
            expect(find.text('差 1 门'), findsOneWidget);
            expect(find.text('通识教育课程'), findsNothing);
            expect(find.text('专业课程必修'), findsNothing);
            expect(find.text('实践教学必修'), findsNothing);

            // Switch to All view: max 1-level groups, pending expanded, satisfied collapsed.
            final categoryFilter = find.byType(AppSegmentedControl<bool>);
            await tester.ensureVisible(categoryFilter);
            await tester.pumpAndSettle();
            await tester.tap(
              find.descendant(
                of: categoryFilter,
                matching: find.text('全部'),
              ),
            );
            await tester.pumpAndSettle();

            expect(find.text('专业课程'), findsOneWidget);
            expect(find.text('专业方向课程'), findsOneWidget);
            expect(find.text('培养方案末级分类'), findsOneWidget);
            expect(find.text('专业核心课程'), findsOneWidget);
            expect(find.text('专业课程必修'), findsNothing);
            expect(find.text('实践教学必修'), findsNothing);
            expect(find.text('通识教育课程'), findsOneWidget);
            expect(find.text('全校通识课程'), findsNothing);

            // Parent and indented child badges stay aligned on the same right edge.
            final parentBadgeRight = tester
                .getTopRight(
                  find
                      .descendant(
                        of: find.byKey(
                          const ValueKey('progress-module-0-professional'),
                        ),
                        matching: find.byType(AppStatusBadge),
                      )
                      .first,
                )
                .dx;
            final childBadgeRight = tester
                .getTopRight(
                  find.descendant(
                    of: find.byKey(
                      const ValueKey('progress-item-0-professional-deep'),
                    ),
                    matching: find.byType(AppStatusBadge),
                  ),
                )
                .dx;
            expect(childBadgeRight, closeTo(parentBadgeRight, 0.5));

            await captureDesktopUi(tester, 'progress-all-$width');

            // Expanding a satisfied group reveals its flattened child.
            final generalGroup = find.byKey(
              const ValueKey('progress-module-0-general'),
            );
            await tester.scrollUntilVisible(
              generalGroup,
              180,
              scrollable: find.byType(Scrollable).first,
            );
            await tester.pumpAndSettle();
            await tester.tap(generalGroup);
            await tester.pumpAndSettle();
            expect(find.text('全校通识课程'), findsOneWidget);

            // Switch back to pending view.
            await tester.scrollUntilVisible(
              categoryFilter,
              -180,
              scrollable: find.byType(Scrollable).first,
            );
            await tester.pumpAndSettle();
            await tester.tap(
              find.descendant(
                of: categoryFilter,
                matching: find.text('待满足'),
              ),
            );
            await tester.pumpAndSettle();
            expect(find.text('通识教育课程'), findsNothing);
          }
          await tester.scrollUntilVisible(
            find.byKey(const ValueKey('progress-source-disclosure')),
            220,
            scrollable: find.byType(Scrollable).first,
          );
          await tester.pumpAndSettle();
          await tester.tap(
            find.byKey(const ValueKey('progress-source-disclosure')),
          );
          await tester.pumpAndSettle();
          await tester.ensureVisible(find.text('查看教务明细'));
          await tester.pumpAndSettle();
          await tester.tap(find.text('查看教务明细'));
          await tester.pumpAndSettle();
          expect(
            opened.single.queryParameters['appId'],
            dark ? graduateProgressApp : undergraduateProgressApp,
          );
          await tester.binding.handlePopRoute();
          await tester.pumpAndSettle();
          await tester.ensureVisible(find.text('厦大指南'));
          await tester.tap(find.text('厦大指南'));
          await tester.pumpAndSettle();
          expect(find.byType(CampusGuidesPage), findsOneWidget);
          await captureDesktopUi(tester, 'guides-directory-$width-$dark');
          await tester.enterText(
            find.byKey(const ValueKey('guide-search-field')),
            '补办校园卡',
          );
          await tester.pumpAndSettle();
          await tester.tap(find.text('校园卡服务'));
          await tester.pumpAndSettle();
          expect(find.byType(CampusGuidePage), findsOneWidget);
          expect(find.text('查看官方原文').hitTestable(), findsNothing);
          await captureDesktopUi(tester, 'guide-detail-$width-$dark');
          await tester.ensureVisible(find.text('补办实体校园卡'));
          await tester.pumpAndSettle();
          await tester.tap(find.text('补办实体校园卡'));
          await tester.pumpAndSettle();
          expect(opened.last.path, '/info/1191/5911.htm');

          await tester.scrollUntilVisible(
            find.byKey(const ValueKey('guide-source-disclosure')),
            240,
            scrollable: find.byType(Scrollable).last,
          );
          await tester.pumpAndSettle();
          await tester.tap(
            find.byKey(const ValueKey('guide-source-disclosure')),
          );
          await tester.pumpAndSettle();
          expect(find.textContaining('核对日期'), findsOneWidget);
          final original = find.byKey(const ValueKey('guide-original-link'));
          await tester.ensureVisible(original);
          await tester.pumpAndSettle();
          final align = find
              .ancestor(of: original, matching: find.byType(Align))
              .first;
          expect(tester.getSize(original).width, lessThan(240));
          expect(
            tester.getRect(original).right,
            closeTo(tester.getRect(align).right, 1),
          );

          await tester.ensureVisible(find.text('查看官方原文'));
          await tester.pumpAndSettle();
          await tester.tap(find.text('查看官方原文'));
          await tester.pumpAndSettle();
          expect(opened.last.host, 'inc.xmu.edu.cn');
          await tester.binding.handlePopRoute();
          await tester.pumpAndSettle();
          expect(find.text('校园卡服务'), findsOneWidget);
          expect(tester.takeException(), isNull);
        },
      );
    }
  }
  testWidgets('wiki topics replace abstract filters on narrow enlarged text', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        theme: desktopCaptureTheme(
          AppTheme.light().copyWith(platform: TargetPlatform.android),
        ),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(1.4)),
          child: child!,
        ),
        home: const CampusGuidesPage(),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('对照'), findsNothing);
    expect(find.byType(AppShellSelect<String>), findsNothing);
    await tester.scrollUntilVisible(
      find.text('住宿与生活'),
      160,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('住宿与生活'));
    await tester.pumpAndSettle();
    expect(find.byType(CampusGuideTopicPage), findsOneWidget);
    await tester.tap(find.text('校园卡服务'));
    await tester.pumpAndSettle();
    expect(find.text('补办实体校园卡'), findsOneWidget);
    expect(find.textContaining('以学校'), findsNothing);
    expect(tester.takeException(), isNull);
  });
  testWidgets('wiki browsing, related reading, back and search recovery', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1104, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        theme: desktopCaptureTheme(
          AppTheme.light().copyWith(platform: TargetPlatform.windows),
        ),
        builder: (_, child) => RepaintBoundary(
          key: const ValueKey('desktop-ui-capture'),
          child: child!,
        ),
        home: const CampusGuidesPage(),
      ),
    );
    await tester.pumpAndSettle();
    await captureDesktopUi(tester, 'wiki-01-home');
    await tester.tap(find.text('账号与网络'));
    await tester.pumpAndSettle();
    await captureDesktopUi(tester, 'wiki-02-topic');
    await tester.tap(find.text('校园网与密码'));
    await tester.pumpAndSettle();
    await captureDesktopUi(tester, 'wiki-03-article');
    await tester.scrollUntilVisible(find.text('校外访问与 VPN'), 200);
    await tester.pumpAndSettle();
    await tester.tap(find.text('校外访问与 VPN'));
    await tester.pumpAndSettle();
    expect(find.byType(CampusGuidePage), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('校园网与密码'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(CampusGuideTopicPage), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    final search = find.byKey(const ValueKey('guide-search-field'));
    await tester.enterText(search, '不存在的事项zz');
    await tester.pumpAndSettle();
    expect(find.text('没有找到相关词条'), findsOneWidget);
    await tester.tap(find.text('浏览全部主题'));
    await tester.pumpAndSettle();
    expect(find.text('按主题浏览'), findsOneWidget);
    await tester.tap(find.text('补办校园卡'));
    await tester.pumpAndSettle();
    await captureDesktopUi(tester, 'wiki-04-card-actions');
    expect(find.text('补办实体校园卡'), findsOneWidget);
    expect(find.text('查看官方原文').hitTestable(), findsNothing);
    expect(tester.takeException(), isNull);
  });
  test('specific answers and locations are searchable in both indexes', () {
    final queries = {
      '图书馆暂离多久': 'library-seat',
      '研讨间取消提前多久': 'library-room',
      '颂恩楼 身份证': 'card',
      '首次启用学生邮箱': 'mail',
    };
    for (final entry in queries.entries) {
      final guide = campusGuides.singleWhere((e) => e.id == entry.value);
      expect(
        campusSearchMatches(entry.key, guide.searchText),
        true,
        reason: entry.key,
      );
      final indexed = campusSearchGuides.singleWhere(
        (e) => e.title == guide.title,
      );
      expect(
        campusSearchMatches(entry.key, indexed.keywords),
        true,
        reason: entry.key,
      );
    }
    expect(
      campusSearchMatches(
        '图书馆火星飞船',
        campusGuides.map((e) => e.searchText).join(' '),
      ),
      false,
    );
    expect(
      campusSearchMatches(
        'vpnunknown',
        campusGuides.map((e) => e.searchText).join(' '),
      ),
      false,
    );
  });
  testWidgets('global natural-language search opens the same guide detail', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          secureStoreProvider.overrideWithValue(SecureStore.memory()),
          campusCachedDataProvider.overrideWith(
            (ref) async => const CampusCachedData(),
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.light(),
          home: const CampusSearchPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('campus-search-field')),
      '怎么预约图书馆座位',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('图书馆座位预约'));
    await tester.pumpAndSettle();
    expect(find.byType(CampusGuidePage), findsOneWidget);
    expect(find.textContaining('XMULibrary'), findsOneWidget);
  });
  for (final kind in CampusGuideKind.values) {
    testWidgets(
      'content template $kind remains readable on a narrow enlarged display',
      (tester) async {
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
              builder: (context, child) => RepaintBoundary(
                key: const ValueKey('desktop-ui-capture'),
                child: MediaQuery(
                  data: MediaQuery.of(
                    context,
                  ).copyWith(textScaler: const TextScaler.linear(1.4)),
                  child: child!,
                ),
              ),
              home: CampusGuidePage(guide: guide),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await captureDesktopUi(tester, 'guide-template-${kind.name}-320-large');
        expect(tester.takeException(), isNull);
      },
    );
  }

  for (final width in [320.0, 390.0, 1104.0]) {
    testWidgets(
      'tools directory shows cached credit summary without network at $width',
      (tester) async {
        final cached = AcademicProgressSnapshot(
          graduate: false,
          fetchedAt: DateTime(2026, 11, 25, 1, 0),
          credits: const [
            AcademicCreditProgress(
              title: '计算机科学与技术主修方案',
              requiredCredits: 160,
              completedCredits: 122.5,
              selectedCredits: 18,
            ),
          ],
        );
        SharedPreferences.setMockInitialValues({
          academicProgressCacheKey(1, 1): jsonEncode(cached.toJson()),
        });
        tester.view.physicalSize = Size(width, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              secureStoreProvider.overrideWithValue(SecureStore.memory()),
              authControllerProvider.overrideWith((ref) => _Auth()),
              currentTeachingCoursesProvider.overrideWith((ref) async => []),
              campusCachedDataProvider.overrideWith(
                (ref) async => const CampusCachedData(),
              ),
              academicProgressReaderProvider.overrideWithValue(
                () => throw StateError('tools directory must not fetch network'),
              ),
            ],
            child: MaterialApp(
              theme: desktopCaptureTheme(
                AppTheme.light().copyWith(
                  platform: width < 500
                      ? TargetPlatform.android
                      : TargetPlatform.windows,
                ),
              ),
              builder: (context, child) => RepaintBoundary(
                key: const ValueKey('desktop-ui-capture'),
                child: MediaQuery(
                  data: MediaQuery.of(context).copyWith(
                    textScaler: width <= 320
                        ? const TextScaler.linear(1.4)
                        : TextScaler.noScaling,
                  ),
                  child: child!,
                ),
              ),
              home: const CampusToolsPage(),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final tile = find.byKey(const ValueKey('tool-academic-hub'));
        expect(tile, findsOneWidget);
        if (width < 500) {
          expect(
            find.descendant(of: tile, matching: find.text('122.5')),
            findsOneWidget,
          );
          expect(
            find.descendant(of: tile, matching: find.text('/160')),
            findsOneWidget,
          );
        } else {
          expect(
            find.descendant(of: tile, matching: find.text('122.5')),
            findsOneWidget,
          );
          expect(
            find.descendant(of: tile, matching: find.text('/160')),
            findsOneWidget,
          );
          expect(
            find.descendant(of: tile, matching: find.text('学分')),
            findsOneWidget,
          );
          await captureDesktopUi(tester, 'tools-progress-summary-1104');
        }
        expect(tester.takeException(), isNull);
      },
    );
  }
}
