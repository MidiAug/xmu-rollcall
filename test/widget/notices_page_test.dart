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
import 'package:xmu_rollcall/features/notices/notice_client.dart';
import 'package:xmu_rollcall/features/notices/notice_models.dart';
import 'package:xmu_rollcall/features/notices/notice_providers.dart';
import 'package:xmu_rollcall/features/notices/notices_page.dart';

import '../fixtures/preview_fonts.dart';

class _FakeNoticeClient extends CampusNoticeClient {
  @override
  Future<List<CampusNoticeItem>> fetchNoticeList(
    NoticeSource source, {
    int limit = 30,
  }) async {
    switch (source.id) {
      case 'jwc':
        return <CampusNoticeItem>[
          CampusNoticeItem(
            id: 'jwc_1',
            sourceId: 'jwc',
            sourceTitle: '教务处',
            title: '关于2026-2027学年春季学期选课与评教的通知',
            url: 'https://jwc.xmu.edu.cn/info/1002/8891.htm',
            publishedAt: DateTime(2026, 11, 29),
            tags: const <String>['评教', '选课'],
            suggestedAction: '前往教务办理',
          ),
        ];
      case 'xsc':
        return <CampusNoticeItem>[
          CampusNoticeItem(
            id: 'xsc_1',
            sourceId: 'xsc',
            sourceTitle: '学生处',
            title: '关于2026年寒假离留校登记及医保报销截止的通知',
            url: 'https://xsc.xmu.edu.cn/info/1001/5510.htm',
            publishedAt: DateTime(2026, 11, 28),
            tags: const <String>['离留校', '医保', '截止'],
            suggestedAction: '查看学工与指南',
          ),
        ];
      case 'informatics':
        return <CampusNoticeItem>[
          CampusNoticeItem(
            id: 'info_1',
            sourceId: 'informatics',
            sourceTitle: '信息学院',
            title: '信息学院本科生国家奖学金评审公示',
            url: 'https://informatics.xmu.edu.cn/info/1010/3201.htm',
            publishedAt: DateTime(2026, 11, 27),
            tags: const <String>['奖学金'],
            suggestedAction: '查看学工与指南',
          ),
        ];
      default:
        return const <CampusNoticeItem>[];
    }
  }

  @override
  Future<String> fetchNoticeBody(Uri url) async {
    if (url.host.startsWith('jwc')) {
      return '教务处正文内容：请各位同学在规定时间内完成本学期评教与下学期选课。';
    }
    if (url.host.startsWith('xsc')) {
      return '学生处正文内容：请于截止日期前提交寒假离留校登记表。';
    }
    return '信息学院正文内容：现将本年度奖学金拟推荐名单予以公示。';
  }
}

class _StubStudentProfileNotifier extends AcademicStudentProfileNotifier {
  @override
  Future<AcademicStudentProfile?> build(int arg) async =>
      const AcademicStudentProfile(
        college: '信息学院',
        major: '软件工程',
        educationLevel: '本科生',
      );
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
    campusNoticeClientProvider.overrideWithValue(_FakeNoticeClient()),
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

  testWidgets('wide desktop layout shows split-pane reader, search, and scope filter', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1180, 820);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(_wrap(child: const NoticesPage()));
    await tester.pumpAndSettle();

    expect(find.text('校内通知'), findsOneWidget);
    expect(find.byKey(const ValueKey('notices-reader-pane')), findsOneWidget);
    // First notice is auto-selected and its body is rendered in the right pane.
    expect(find.textContaining('教务处正文内容'), findsOneWidget);
    expect(find.text('查看原文'), findsOneWidget);

    // Selecting another notice updates the right reading pane.
    await tester.tap(find.text('信息学院本科生国家奖学金评审公示'));
    await tester.pumpAndSettle();
    expect(find.textContaining('信息学院正文内容'), findsOneWidget);

    // Scope filter switches to college-only notices.
    await tester.tap(find.text('学院'));
    await tester.pumpAndSettle();
    expect(find.text('信息学院本科生国家奖学金评审公示'), findsWidgets);
    expect(find.text('关于2026-2027学年春季学期选课与评教的通知'), findsNothing);

    // Switch back to all and filter by search query.
    await tester.tap(find.text('全部'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('notices-search-field')),
      '医保',
    );
    await tester.pumpAndSettle();
    expect(find.text('关于2026年寒假离留校登记及医保报销截止的通知'), findsWidgets);
    expect(find.text('信息学院本科生国家奖学金评审公示'), findsNothing);

    expect(tester.takeException(), isNull);
  });

  testWidgets('390px narrow dark screen renders without overflow and pushes detail page', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(_wrap(child: const NoticesPage(), dark: true));
    await tester.pumpAndSettle();

    // Narrow layout uses single-column list without embedded reader pane.
    expect(find.byKey(const ValueKey('notices-reader-pane')), findsNothing);
    expect(find.text('关于2026-2027学年春季学期选课与评教的通知'), findsOneWidget);
    expect(tester.takeException(), isNull);

    // Tapping a notice opens NoticeDetailPage with plain-text body and action.
    await tester.tap(find.text('关于2026-2027学年春季学期选课与评教的通知'));
    await tester.pumpAndSettle();

    expect(find.text('通知详情'), findsOneWidget);
    expect(find.textContaining('教务处正文内容'), findsOneWidget);
    expect(find.text('查看原文'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
