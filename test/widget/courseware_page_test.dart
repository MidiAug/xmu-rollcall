import 'package:cookie_jar/cookie_jar.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xmu_rollcall/core/cache/course_catalog_store.dart';
import 'package:xmu_rollcall/core/network/rate_limiter.dart';
import 'package:xmu_rollcall/core/network/tron_http_client.dart';
import 'package:xmu_rollcall/core/storage/secure_store.dart';
import 'package:xmu_rollcall/core/theme/app_theme.dart';
import 'package:xmu_rollcall/core/theme/app_tokens.dart';
import 'package:xmu_rollcall/features/auth/auth_controller.dart';
import 'package:xmu_rollcall/features/auth/auth_models.dart';
import 'package:xmu_rollcall/features/auth/auth_repository.dart';
import 'package:xmu_rollcall/features/courseware/courseware_models.dart';
import 'package:xmu_rollcall/features/courseware/courseware_page.dart';
import 'package:xmu_rollcall/features/courseware/courseware_providers.dart';
import 'package:xmu_rollcall/features/courseware/courseware_repository.dart';

import '../fixtures/preview_fonts.dart';

class _FakeAuthRepository extends Fake implements AuthRepository {}

class _StubAuthController extends AuthController {
  _StubAuthController({bool signedIn = true}) : super(_FakeAuthRepository()) {
    state = signedIn
        ? const AuthState(
            status: AuthStatus.signedIn,
            profile: UserProfile(id: 42, name: '测试同学'),
          )
        : const AuthState(status: AuthStatus.signedOut);
  }
}

class _FakeCoursewareRepository extends CoursewareRepository {
  _FakeCoursewareRepository(this.snapshots)
    : super(
        http: TronHttpClient(
          store: SecureStore.memory(),
          dio: Dio(),
          cookieJar: CookieJar(),
          rateLimiter: RateLimiter(minInterval: Duration.zero),
        ),
        requestGap: Duration.zero,
      );

  final Map<int, CourseContentSnapshot> snapshots;

  @override
  Future<CourseContentSnapshot> fetchCourseContent(
    int courseId, {
    CancelToken? cancelToken,
  }) async {
    return snapshots[courseId] ??
        CourseContentSnapshot(courseId: courseId, fetchedAt: DateTime.now());
  }
}

final _sampleCourses = [
  const CatalogCourse(id: '101', title: '计算机操作系统原理与实验'),
  const CatalogCourse(id: '202', title: '机器学习导论'),
];

final _sampleSnapshots = <int, CourseContentSnapshot>{
  101: CourseContentSnapshot(
    courseId: 101,
    fetchedAt: DateTime(2026, 11, 30, 12, 0),
    modules: const [
      CourseModule(id: 1, name: '第一章 进程与线程', sort: 1),
      CourseModule(id: 2, name: '第二章 内存管理', sort: 2),
    ],
    activities: [
      CourseMaterialActivity(
        id: 11,
        courseId: 101,
        moduleId: 1,
        title: '进程调度讲义',
        type: 'material',
        uploads: [
          CourseUploadFile(
            id: 1001,
            name: 'ch1_process_scheduling.pdf',
            size: 2 * 1024 * 1024,
            allowDownload: true,
            updatedAt: DateTime(2026, 11, 20),
          ),
        ],
      ),
      CourseMaterialActivity(
        id: 12,
        courseId: 101,
        moduleId: 2,
        title: '虚拟内存演示文稿',
        type: 'material',
        uploads: [
          CourseUploadFile(
            id: 1002,
            name: 'ch2_virtual_memory.pptx',
            size: 5 * 1024 * 1024,
            allowDownload: false,
            updatedAt: DateTime(2026, 11, 25),
          ),
        ],
      ),
      CourseMaterialActivity(
        id: 13,
        courseId: 101,
        moduleId: null,
        title: '实验环境压缩包',
        type: 'material',
        uploads: [
          CourseUploadFile(
            id: 1003,
            name: 'lab_env.zip',
            size: 10 * 1024 * 1024,
            allowDownload: true,
            updatedAt: DateTime(2026, 11, 28),
          ),
        ],
      ),
    ],
    bulletins: [
      CourseBulletin(
        id: 501,
        title: '实验二提交截止时间顺延通知',
        content: '<p>各位同学，实验二提交截止时间顺延至本周日晚十点。</p>',
        authorName: '张老师',
        updatedAt: DateTime(2026, 11, 29, 10, 30),
        uploads: [
          CourseUploadFile(
            id: 2001,
            name: '实验二评分细则.docx',
            size: 512 * 1024,
            allowDownload: true,
            updatedAt: DateTime(2026, 11, 29),
          ),
        ],
      ),
      CourseBulletin(
        id: 502,
        title: '期中答疑安排',
        content: '<p>本周四下午两点在海韵教学楼进行集中答疑。</p>',
        authorName: '李助教',
        updatedAt: DateTime(2026, 11, 26, 14, 0),
      ),
    ],
  ),
  202: CourseContentSnapshot(
    courseId: 202,
    fetchedAt: DateTime(2026, 11, 30, 12, 0),
    modules: const [CourseModule(id: 9, name: '第一周 线性回归', sort: 1)],
    activities: [
      CourseMaterialActivity(
        id: 21,
        courseId: 202,
        moduleId: 9,
        title: '梯度下降推导',
        type: 'material',
        uploads: [
          CourseUploadFile(
            id: 3001,
            name: 'gradient_descent.pdf',
            size: 1536 * 1024,
            allowDownload: true,
            updatedAt: DateTime(2026, 11, 27),
          ),
        ],
      ),
    ],
    bulletins: const [],
  ),
};

Widget _wrap({
  required Widget child,
  bool signedIn = true,
  List<CatalogCourse>? courses,
  Map<int, CourseContentSnapshot>? snapshots,
}) {
  return ProviderScope(
    overrides: [
      authControllerProvider.overrideWith(
        (ref) => _StubAuthController(signedIn: signedIn),
      ),
      coursewareCoursesProvider.overrideWith(
        (ref) async => courses ?? _sampleCourses,
      ),
      coursewareRepositoryProvider.overrideWithValue(
        _FakeCoursewareRepository(snapshots ?? _sampleSnapshots),
      ),
    ],
    child: MaterialApp(
      theme: AppTheme.light(),
      home: AppDensityScope(child: child),
    ),
  );
}

void _assertNoMiddleDots(WidgetTester tester) {
  final dotPattern = RegExp(r'[\u00B7\u2022\u22C5]');
  for (final widget in tester.allWidgets) {
    if (widget is Text && widget.data != null) {
      expect(
        dotPattern.hasMatch(widget.data!),
        isFalse,
        reason: 'Found forbidden middle-dot in Text: "${widget.data}"',
      );
    }
    if (widget is SelectableText && widget.data != null) {
      expect(
        dotPattern.hasMatch(widget.data!),
        isFalse,
        reason: 'Found forbidden middle-dot in SelectableText: "${widget.data}"',
      );
    }
  }
}

void main() {
  setUpAll(loadDesktopPreviewFonts);

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  testWidgets(
    'desktop wide layout renders grouped materials, search, split-pane bulletins, and course switching',
    (tester) async {
      tester.view.physicalSize = const Size(1180, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(_wrap(child: const CoursewarePage()));
      await tester.pumpAndSettle();

      expect(find.text('课件与公告'), findsOneWidget);
      expect(find.text('第一章 进程与线程'), findsOneWidget);
      expect(find.text('第二章 内存管理'), findsOneWidget);
      expect(find.text('其他资料'), findsOneWidget);
      expect(find.text('ch1_process_scheduling.pdf'), findsOneWidget);
      expect(find.text('PDF'), findsOneWidget);
      expect(find.text('2.0 MB'), findsOneWidget);
      expect(find.text('仅在线查看'), findsOneWidget);
      _assertNoMiddleDots(tester);

      // Search filters materials cleanly.
      await tester.enterText(
        find.byKey(const ValueKey('courseware-search-field')),
        'lab_env',
      );
      await tester.pumpAndSettle();
      expect(find.text('lab_env.zip'), findsOneWidget);
      expect(find.text('ch1_process_scheduling.pdf'), findsNothing);

      // Clear search and switch to 课程公告 tab.
      await tester.enterText(
        find.byKey(const ValueKey('courseware-search-field')),
        '',
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('课程公告'));
      await tester.pumpAndSettle();

      final readerPane = find.byKey(
        const ValueKey('courseware-bulletin-reader-pane'),
      );
      expect(readerPane, findsOneWidget);
      expect(
        find.descendant(
          of: readerPane,
          matching: find.textContaining('实验二提交截止时间顺延至本周日晚十点'),
        ),
        findsOneWidget,
      );
      expect(find.text('实验二评分细则.docx'), findsOneWidget);
      _assertNoMiddleDots(tester);

      // Selecting the second bulletin updates the right reader pane.
      await tester.tap(find.text('期中答疑安排'));
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: readerPane,
          matching: find.textContaining('海韵教学楼进行集中答疑'),
        ),
        findsOneWidget,
      );

      // Switch course via AppShellSelect.
      await tester.tap(find.byKey(const ValueKey('courseware-course-select')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('机器学习导论').last);
      await tester.pumpAndSettle();
      expect(find.text('当前课程暂无公告'), findsOneWidget);

      // Switch back to 课件资料 for course 202.
      await tester.tap(find.text('课件资料'));
      await tester.pumpAndSettle();
      expect(find.text('gradient_descent.pdf'), findsOneWidget);
      _assertNoMiddleDots(tester);
    },
  );

  testWidgets('mobile narrow layout pushes CourseBulletinDetailPage on tap', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      _wrap(
        child: const CoursewarePage(initialTab: CoursewareTab.bulletins),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey('courseware-bulletin-reader-pane')),
      findsNothing,
    );
    expect(find.text('实验二提交截止时间顺延通知'), findsOneWidget);

    await tester.tap(find.text('实验二提交截止时间顺延通知'));
    await tester.pumpAndSettle();

    expect(find.text('公告详情'), findsOneWidget);
    expect(find.textContaining('实验二提交截止时间顺延至本周日晚十点'), findsOneWidget);
    expect(find.text('实验二评分细则.docx'), findsOneWidget);
    _assertNoMiddleDots(tester);
  });

  testWidgets('empty course content renders cleanly', (tester) async {
    tester.view.physicalSize = const Size(1000, 760);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      _wrap(
        child: const CoursewarePage(),
        snapshots: {
          101: CourseContentSnapshot(
            courseId: 101,
            fetchedAt: DateTime(2026, 11, 30),
          ),
        },
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('当前课程暂无课件资料'), findsOneWidget);
  });

  testWidgets('signed-out state renders cleanly', (tester) async {
    tester.view.physicalSize = const Size(1000, 760);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      _wrap(child: const CoursewarePage(), signedIn: false),
    );
    await tester.pumpAndSettle();
    expect(find.text('请先登录畅课账号'), findsOneWidget);
  });
}
