import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xmu_rollcall/core/theme/app_theme.dart';
import 'package:xmu_rollcall/core/theme/app_tokens.dart';
import 'package:xmu_rollcall/features/academic/academic_student_profile_provider.dart';
import 'package:xmu_rollcall/features/auth/auth_controller.dart';
import 'package:xmu_rollcall/features/auth/auth_models.dart';
import 'package:xmu_rollcall/features/auth/auth_repository.dart';
import 'package:xmu_rollcall/features/study_resources/study_resource_github_client.dart';
import 'package:xmu_rollcall/features/study_resources/study_resource_models.dart';
import 'package:xmu_rollcall/features/study_resources/study_resource_providers.dart';
import 'package:xmu_rollcall/features/study_resources/study_resources_page.dart';

import '../fixtures/preview_fonts.dart';

class _FakeGithubClient extends StudyResourceGithubClient {
  @override
  Future<StudyDirectoryListing?> fetchDirectory(
    String owner,
    String repo, {
    String path = '',
    String? branch,
    String? etag,
  }) async {
    if (path.isEmpty) {
      return StudyDirectoryListing(
        fetchedAt: DateTime(2026, 11, 30),
        entries: const [
          StudyRepoEntry(
            name: '大二上',
            path: '大二上',
            isDirectory: true,
          ),
          StudyRepoEntry(
            name: 'README.md',
            path: 'README.md',
            isDirectory: false,
            sizeBytes: 1280,
            downloadUrl:
                'https://raw.githubusercontent.com/lovemaoli/XMU_SeLearning/main/README.md',
            htmlUrl:
                'https://github.com/lovemaoli/XMU_SeLearning/blob/main/README.md',
          ),
        ],
      );
    }
    return StudyDirectoryListing(
      fetchedAt: DateTime(2026, 11, 30),
      entries: const [
        StudyRepoEntry(
          name: '数据结构期末真题.pdf',
          path: '大二上/数据结构期末真题.pdf',
          isDirectory: false,
          sizeBytes: 2457600,
          downloadUrl:
              'https://raw.githubusercontent.com/lovemaoli/XMU_SeLearning/main/exam.pdf',
          htmlUrl:
              'https://github.com/lovemaoli/XMU_SeLearning/blob/main/exam.pdf',
        ),
      ],
    );
  }

  @override
  Future<String> fetchTextPreview(
    String rawDownloadUrl, {
    required StudyResourcePrefs prefs,
  }) async => '# 厦大软工学习材料\n欢迎按课程目录浏览历年试卷与笔记。';
}

class _StubStudentProfileNotifier extends AcademicStudentProfileNotifier {
  @override
  Future<AcademicStudentProfile?> build(int arg) async =>
      const AcademicStudentProfile(college: '信息学院', major: '软件工程');
}

class _FakeAuthRepository extends Fake implements AuthRepository {}

class _StubAuthController extends AuthController {
  _StubAuthController() : super(_FakeAuthRepository()) {
    state = const AuthState(
      status: AuthStatus.signedIn,
      profile: UserProfile(id: 42, name: '测试同学'),
    );
  }
}

Widget _wrap({required Widget child, bool dark = false}) => ProviderScope(
  overrides: [
    authControllerProvider.overrideWith((ref) => _StubAuthController()),
    studyResourceGithubClientProvider.overrideWithValue(_FakeGithubClient()),
    academicStudentProfileProvider.overrideWith(
      () => _StubStudentProfileNotifier(),
    ),
  ],
  child: MaterialApp(
    theme: dark ? AppTheme.dark() : AppTheme.light(),
    home: AppDensityScope(child: child),
  ),
);

void main() {
  setUpAll(loadDesktopPreviewFonts);

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  testWidgets('filters, favorites, and prioritizes college-matched repos', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1100, 820);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(_wrap(child: const StudyResourcesPage()));
    await tester.pumpAndSettle();

    expect(find.text('学习资料'), findsOneWidget);
    expect(find.text('厦大软件工程学习材料'), findsOneWidget);
    expect(find.text('本院相关'), findsWidgets);

    // Search filters catalog down to matching repo.
    await tester.enterText(
      find.byKey(const ValueKey('study-resources-search-field')),
      'SeLearning',
    );
    await tester.pumpAndSettle();
    expect(find.text('厦大软件工程学习材料'), findsOneWidget);
    expect(find.text('浙大课程攻略共享计划'), findsNothing);

    // Toggle favorite and switch to favorites segment.
    await tester.tap(find.byTooltip('收藏资料库').first);
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const ValueKey('study-resources-search-field')),
      '',
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('已收藏'));
    await tester.pumpAndSettle();
    expect(find.text('厦大软件工程学习材料'), findsOneWidget);
    expect(find.text('厦门大学攻略大全'), findsNothing);
  });

  testWidgets('browses nested GitHub directory tree and opens file actions', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(980, 780);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      _wrap(child: const StudyResourcesPage(initialQuery: 'SeLearning')),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('浏览目录'));
    await tester.pumpAndSettle();

    // Root directory entries and README disclosure are visible.
    expect(find.text('大二上'), findsOneWidget);
    expect(find.text('仓库说明（README.md）'), findsOneWidget);

    // Expand README preview.
    await tester.tap(find.text('仓库说明（README.md）'));
    await tester.pumpAndSettle();
    expect(find.textContaining('欢迎按课程目录浏览历年试卷与笔记'), findsOneWidget);

    // Enter subdirectory.
    await tester.tap(find.text('大二上'));
    await tester.pumpAndSettle();
    expect(find.text('数据结构期末真题.pdf'), findsOneWidget);

    // Tap file to show accelerated action sheet.
    await tester.tap(find.text('数据结构期末真题.pdf'));
    await tester.pumpAndSettle();
    expect(find.text('加速打开或下载'), findsOneWidget);
    expect(find.text('复制加速链接'), findsOneWidget);
    expect(find.text('查看原站页面'), findsOneWidget);

    await tester.tap(find.byTooltip('关闭'));
    await tester.pumpAndSettle();

    // Navigate back to root via breadcrumb.
    await tester.tap(find.text('根目录'));
    await tester.pumpAndSettle();
    expect(find.text('大二上'), findsOneWidget);
  });

  testWidgets('renders cleanly in narrow dark mode without overflow', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      _wrap(child: const StudyResourcesPage(), dark: true),
    );
    await tester.pumpAndSettle();

    expect(find.text('学习资料'), findsOneWidget);
    expect(find.text('厦大软件工程学习材料'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
