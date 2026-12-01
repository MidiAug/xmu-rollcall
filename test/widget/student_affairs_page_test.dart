import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xmu_rollcall/app/chrome.dart';
import 'package:xmu_rollcall/core/theme/app_tokens.dart';
import 'package:xmu_rollcall/core/network/rate_limiter.dart';
import 'package:xmu_rollcall/core/theme/app_theme.dart';
import 'package:xmu_rollcall/features/academic/academic_access.dart';
import 'package:xmu_rollcall/features/academic/academic_identity.dart';
import 'package:xmu_rollcall/features/browser/browser_session.dart';
import 'package:xmu_rollcall/features/student_affairs/student_affairs_page.dart';
import 'package:xmu_rollcall/features/student_affairs/student_affairs_providers.dart';

class _FixtureStudentAffairsClient extends StudentAffairsClient {
  _FixtureStudentAffairsClient(this.snapshot)
    : super(limiter: RateLimiter(minInterval: Duration.zero));

  final StudentAffairsSnapshot snapshot;

  @override
  Future<void> connect({
    required String username,
    String? password,
    dynamic sso,
  }) async {}

  @override
  Future<StudentAffairsSnapshot> fetchSnapshot() async => snapshot;
}

const _fixtureSnapshot = StudentAffairsSnapshot(
  processes: [
    XmuxgProcessInstance(
      id: 'p1',
      appName: '请假申请',
      businessName: '事假审批',
      currentNodeName: '辅导员审核',
      status: 'RUNNING',
      updateTime: '2026-12-01 09:00:00',
    ),
    XmuxgProcessInstance(
      id: 'p2',
      appName: '在校证明办理',
      businessName: '证明申请',
      currentNodeName: '已归档',
      status: 'END',
      result: 'SUCCESS',
      updateTime: '2026-11-25 14:20:00',
    ),
  ],
  processTotal: 2,
  todos: [],
  todoTotal: 0,
  menus: [
    XmuxgMenuItem(
      id: 'm-msg',
      code: 'MESSAGE_BOX',
      name: '消息盒子',
      url: '/messageBox/myMessage',
      sort: 1,
    ),
    XmuxgMenuItem(
      id: 'm-group',
      code: 'DAILY',
      name: '日常服务',
      sort: 2,
      subMenus: [
        XmuxgMenuItem(
          id: 'm-mental',
          code: 'MENTALITY_RESERVATION',
          name: '心理预约',
          url: '/mental/reserve',
          level: 2,
          sort: 1,
        ),
        XmuxgMenuItem(
          id: 'm-work',
          code: 'WORK_STUDY',
          name: '勤工助学',
          url: '/workStudy/home',
          level: 2,
          sort: 2,
        ),
      ],
    ),
  ],
);

Future<void> _pumpPage(
  WidgetTester tester, {
  StudentAffairsSnapshot snapshot = _fixtureSnapshot,
  double width = 1024,
}) async {
  tester.view.physicalSize = Size(width, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  SharedPreferences.setMockInitialValues({});

  final client = _FixtureStudentAffairsClient(snapshot);

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        browserIdentityProvider.overrideWithValue((
          ownerId: 1,
          userId: 1,
          assistId: null,
        )),
        studentAffairsClientFactoryProvider.overrideWithValue(() => client),
        academicIdentityResolverProvider.overrideWithValue(
          (uid) async => AcademicIdentity(
            username: '20260000000001',
            isCurrent: () async => true,
          ),
        ),
      ],
      child: MaterialApp(
        theme: AppTheme.light().copyWith(
          platform: width < 500
              ? TargetPlatform.android
              : TargetPlatform.windows,
        ),
        home: const AppDensityScope(child: StudentAffairsPage()),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'renders applications, supports search, empty todo state, and services menu',
    (tester) async {
      await _pumpPage(tester);

      expect(find.text('学工办事'), findsOneWidget);
      expect(find.text('我的申请'), findsOneWidget);
      expect(find.text('待办事项'), findsOneWidget);
      expect(find.text('快捷服务'), findsOneWidget);

      // Default tab: 我的申请
      expect(find.text('请假申请'), findsOneWidget);
      expect(find.text('在校证明办理'), findsOneWidget);
      expect(find.text('办理中'), findsOneWidget);
      expect(find.text('已通过'), findsOneWidget);

      // Search filters applications
      await tester.enterText(find.byType(TextField), '请假');
      await tester.pumpAndSettle();
      expect(find.text('请假申请'), findsOneWidget);
      expect(find.text('在校证明办理'), findsNothing);

      // Clear search
      await tester.enterText(find.byType(TextField), '');
      await tester.pumpAndSettle();

      // Switch to 待办事项 (empty state)
      await tester.tap(find.text('待办事项'));
      await tester.pumpAndSettle();
      expect(find.text('当前没有待办事项'), findsOneWidget);

      // Switch to 快捷服务 (nested menus)
      await tester.tap(find.text('快捷服务'));
      await tester.pumpAndSettle();
      expect(find.text('常用服务'), findsOneWidget);
      expect(find.text('日常服务'), findsOneWidget);
      expect(find.text('心理预约'), findsOneWidget);
      expect(find.text('勤工助学'), findsOneWidget);

      final sections = tester
          .widgetList<SettingsSection>(find.byType(SettingsSection))
          .toList();
      expect(sections, hasLength(2));
      expect(sections[0].header, '常用服务');
      expect(sections[0].padTop, isFalse);
      expect(sections[1].header, '日常服务');
      expect(sections[1].padTop, isTrue);

      // Search filters services
      await tester.enterText(find.byType(TextField), '心理');
      await tester.pumpAndSettle();
      expect(find.text('心理预约'), findsOneWidget);
      expect(find.text('勤工助学'), findsNothing);

      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('renders cleanly on narrow mobile viewport', (tester) async {
    await _pumpPage(tester, width: 360);
    expect(find.text('学工办事'), findsOneWidget);
    expect(find.text('请假申请'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
