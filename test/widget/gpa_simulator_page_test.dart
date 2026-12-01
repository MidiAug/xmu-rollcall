import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xmu_rollcall/core/theme/app_theme.dart';
import 'package:xmu_rollcall/features/auth/auth_controller.dart';
import 'package:xmu_rollcall/features/auth/auth_models.dart';
import 'package:xmu_rollcall/features/auth/auth_repository.dart';
import 'package:xmu_rollcall/features/grades/gpa_simulator_page.dart';
import 'package:xmu_rollcall/features/grades/grade_models.dart';
import 'package:xmu_rollcall/features/grades/grade_providers.dart';

import '../fixtures/preview_fonts.dart';

class _FakeAuthRepo extends Fake implements AuthRepository {}

class _SignedInAuth extends AuthController {
  _SignedInAuth() : super(_FakeAuthRepo()) {
    state = const AuthState(
      status: AuthStatus.signedIn,
      profile: UserProfile(id: 1, name: 'Test'),
    );
  }
}

class _SampleGrades extends GradeNotifier {
  @override
  Future<GradeSnapshot> build() async => GradeSnapshot(
    at: DateTime(2026, 10, 28, 10),
    term: '20261',
    records: [
      GradeRecord({
        'WID': 'c1',
        'KCM': '程序设计基础',
        'XNXQDM': '2026-2027-1',
        'XF': 2,
        'JDF': 4.0,
        'ZCJ': 95,
      }),
      GradeRecord({
        'WID': 'c2',
        'KCM': '高等数学上学期超长课程名称用于检验窄屏不溢出与单行截断效果',
        'XNXQDM': '2025-2026-2',
        'XF': 2,
        'JDF': 2.0,
        'ZCJ': 70,
      }),
    ],
  );
}

void main() {
  setUpAll(loadDesktopPreviewFonts);
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('adding simulated course updates GPA in real time and resets cleanly', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1120, 820);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authControllerProvider.overrideWith((_) => _SignedInAuth()),
          gradeSnapshotProvider.overrideWith(_SampleGrades.new),
        ],
        child: MaterialApp(
          theme: AppTheme.light().copyWith(platform: TargetPlatform.windows),
          home: const GpaSimulatorPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Baseline: (2*4.0 + 2*2.0) / 4 = 3.00
    expect(
      tester.widget<Text>(find.byKey(const ValueKey('sim-actual-gpa'))).data,
      '3.00',
    );
    expect(
      tester.widget<Text>(find.byKey(const ValueKey('sim-simulated-gpa'))).data,
      '3.00',
    );

    // Add a 4-credit course with score 92 (4.0) => (12 + 16) / 8 = 3.50 (+0.50)
    await tester.enterText(
      find.byKey(const ValueKey('sim-add-title')),
      '操作系统',
    );
    await tester.enterText(
      find.byKey(const ValueKey('sim-add-credits')),
      '4',
    );
    await tester.enterText(
      find.byKey(const ValueKey('sim-add-score')),
      '92',
    );
    await tester.tap(find.byKey(const ValueKey('sim-add-submit')));
    await tester.pumpAndSettle();

    expect(find.text('操作系统'), findsOneWidget);
    expect(
      tester.widget<Text>(find.byKey(const ValueKey('sim-actual-gpa'))).data,
      '3.00',
    );
    expect(
      tester.widget<Text>(find.byKey(const ValueKey('sim-simulated-gpa'))).data,
      '3.50',
    );
    expect(find.text('+0.50'), findsOneWidget);

    // Reset restores simulated GPA back to 3.00 and clears added courses
    await tester.tap(find.byKey(const ValueKey('sim-reset-button')));
    await tester.pumpAndSettle();

    expect(find.text('操作系统'), findsNothing);
    expect(
      tester.widget<Text>(find.byKey(const ValueKey('sim-simulated-gpa'))).data,
      '3.00',
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('390px narrow dark screen renders without overflow', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authControllerProvider.overrideWith((_) => _SignedInAuth()),
          gradeSnapshotProvider.overrideWith(_SampleGrades.new),
        ],
        child: MaterialApp(
          theme: AppTheme.dark().copyWith(platform: TargetPlatform.android),
          home: const GpaSimulatorPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Add a course and override an existing course on narrow screen
    await tester.enterText(
      find.byKey(const ValueKey('sim-add-title')),
      '深度学习导论',
    );
    await tester.enterText(
      find.byKey(const ValueKey('sim-add-credits')),
      '2',
    );
    await tester.enterText(
      find.byKey(const ValueKey('sim-add-score')),
      '95',
    );
    await tester.tap(find.byKey(const ValueKey('sim-add-submit')));
    await tester.pumpAndSettle();

    expect(
      tester.widget<Text>(find.byKey(const ValueKey('sim-simulated-gpa'))).data,
      '3.33',
    );
    expect(find.text('+0.33'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
