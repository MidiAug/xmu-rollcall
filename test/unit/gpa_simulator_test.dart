import 'package:flutter_test/flutter_test.dart';
import 'package:xmu_rollcall/features/grades/gpa_simulator.dart';
import 'package:xmu_rollcall/features/grades/grade_models.dart';

GradeRecord _record(
  String id, {
  double credits = 2,
  Object points = 3.0,
  Object score = 80,
  String category = '',
  Map<String, dynamic> extra = const {},
}) => GradeRecord({
  'WID': id,
  'KCM': '课程 $id',
  'XNXQDM': '2025-2026-2',
  'XF': credits,
  'JDF': points,
  'ZCJ': score,
  if (category.isNotEmpty) 'KCLBDM_DISPLAY': category,
  ...extra,
});

void main() {
  group('xmuUndergraduatePointsForScore & letter', () {
    test('follows XMU 2022 4.0 grading brackets accurately', () {
      expect(xmuUndergraduatePointsForScore(100), 4.0);
      expect(xmuUndergraduatePointsForScore(90), 4.0);
      expect(xmuUndergraduatePointsForScore(89), 3.7);
      expect(xmuUndergraduatePointsForScore(85), 3.7);
      expect(xmuUndergraduatePointsForScore(81), 3.3);
      expect(xmuUndergraduatePointsForScore(78), 3.0);
      expect(xmuUndergraduatePointsForScore(75), 2.7);
      expect(xmuUndergraduatePointsForScore(72), 2.3);
      expect(xmuUndergraduatePointsForScore(68), 2.0);
      expect(xmuUndergraduatePointsForScore(67), 1.7);
      expect(xmuUndergraduatePointsForScore(64), 1.7);
      expect(xmuUndergraduatePointsForScore(60), 1.0);
      expect(xmuUndergraduatePointsForScore(59), 0.0);
      expect(xmuUndergraduatePointsForScore(-1), isNull);
      expect(xmuUndergraduatePointsForScore(101), isNull);

      expect(xmuUndergraduatePointsForLetter('A+'), 4.0);
      expect(xmuUndergraduatePointsForLetter('A-'), 3.7);
      expect(xmuUndergraduatePointsForLetter('C-'), 1.7);
      expect(xmuUndergraduatePointsForLetter('F'), 0.0);
      expect(xmuUndergraduatePointsForLetter('P'), isNull);
    });
  });

  group('computeSimulatedGpa', () {
    test('matches calculateGpa baseline when simulation is empty', () {
      final records = [
        _record('a', credits: 3, points: 3.7, score: 87),
        _record('b', credits: 2, points: 2.0, score: 70),
        _record('pass', credits: 2, points: 4.0, score: 'P', extra: {'DJCJLXDM': '200'}),
        _record('na', credits: 2, points: 'N/A', score: 90),
        _record('honors', credits: 1, points: 4.5, score: 98),
      ];
      final baseline = calculateGpa(records);
      final sim = computeSimulatedGpa(records, const GpaSimulationState());

      expect(sim.actualGpa, closeTo(baseline.gpa!, 1e-10));
      expect(sim.simulatedGpa, closeTo(baseline.gpa!, 1e-10));
      expect(sim.delta, closeTo(0.0, 1e-10));
      expect(sim.actualCredits, baseline.credits);
      expect(sim.simulatedCredits, baseline.credits);
      expect(sim.actualAverage, closeTo(baseline.average!, 1e-10));
    });

    test('adds hypothetical courses by score, letter grade and explicit points', () {
      final records = [
        _record('a', credits: 2, points: 3.0, score: 80),
      ];
      var state = const GpaSimulationState()
          .withAddedCourse(
            const SimulatedCourse(
              id: 'sim-1',
              title: '操作系统',
              credits: 4,
              numericScore: 92, // 4.0
            ),
          )
          .withAddedCourse(
            const SimulatedCourse(
              id: 'sim-2',
              title: '计算机网络',
              credits: 2,
              letterGrade: 'A-', // 3.7
            ),
          )
          .withAddedCourse(
            const SimulatedCourse(
              id: 'sim-3',
              title: '荣誉研讨',
              credits: 2,
              explicitPoints: 4.5,
            ),
          );

      final result = computeSimulatedGpa(records, state);
      // (2*3.0 + 4*4.0 + 2*3.7 + 2*4.5) / 10 = (6 + 16 + 7.4 + 9) / 10 = 3.84
      expect(result.actualGpa, closeTo(3.0, 1e-10));
      expect(result.simulatedGpa, closeTo(3.84, 1e-10));
      expect(result.delta, closeTo(0.84, 1e-10));
      expect(result.actualCredits, 2.0);
      expect(result.simulatedCredits, 10.0);
      expect(result.simulatedCount, 4);
    });

    test('overrides existing course score for retake simulation', () {
      final records = [
        _record('a', credits: 3, points: 0.0, score: 50),
        _record('b', credits: 3, points: 4.0, score: 95),
      ];
      final state = const GpaSimulationState().withOverride(
        'a',
        const SimulatedCourseOverride(numericScore: 86), // 3.7
      );
      final result = computeSimulatedGpa(records, state);
      // actual: (0 + 12) / 6 = 2.0
      // simulated: (3*3.7 + 12) / 6 = 23.1 / 6 = 3.85
      expect(result.actualGpa, closeTo(2.0, 1e-10));
      expect(result.simulatedGpa, closeTo(3.85, 1e-10));
      expect(result.delta, closeTo(1.85, 1e-10));
      expect(result.actualCredits, 6.0);
      expect(result.simulatedCredits, 6.0);
    });

    test('ignores zero-credit simulated courses consistently with GradeRecord', () {
      final records = [
        _record('a', credits: 2, points: 3.3, score: 82),
      ];
      final state = const GpaSimulationState().withAddedCourse(
        const SimulatedCourse(
          id: 'sim-zero',
          title: '零学分讲座',
          credits: 0,
          numericScore: 100,
        ),
      );
      final result = computeSimulatedGpa(records, state);
      expect(result.actualGpa, closeTo(3.3, 1e-10));
      expect(result.simulatedGpa, closeTo(3.3, 1e-10));
      expect(result.delta, closeTo(0.0, 1e-10));
      expect(result.simulatedCredits, 2.0);
      expect(result.simulatedCount, 1);
    });

    test('respects general education exclusion and graduate rule', () {
      final records = [
        _record('major', credits: 2, points: 4.0, score: 95),
        _record(
          'gen',
          credits: 2,
          points: 2.0,
          score: 70,
          category: '通识教育课程',
        ),
      ];
      final excludedGen = computeSimulatedGpa(
        records,
        const GpaSimulationState().withOverride(
          'gen',
          const SimulatedCourseOverride(numericScore: 95),
        ),
        excludeGeneral: true,
      );
      expect(excludedGen.actualGpa, closeTo(4.0, 1e-10));
      expect(excludedGen.simulatedGpa, closeTo(4.0, 1e-10));
      expect(excludedGen.simulatedCredits, 2.0);

      // Graduate mode does not apply undergraduate score-to-point conversion
      final gradRecords = [
        _record(
          'g1',
          credits: 2,
          points: 3.5,
          score: 88,
          extra: {'GRADE_SYSTEM': 'graduate'},
        ),
      ];
      final gradState = const GpaSimulationState()
          .withAddedCourse(
            const SimulatedCourse(
              id: 'sim-score-only',
              title: '未填绩点课',
              credits: 2,
              numericScore: 95,
            ),
          )
          .withAddedCourse(
            const SimulatedCourse(
              id: 'sim-pts',
              title: '研究生专业课',
              credits: 2,
              explicitPoints: 4.0,
            ),
          );
      final gradResult = computeSimulatedGpa(
        gradRecords,
        gradState,
        graduate: true,
      );
      expect(gradResult.actualGpa, closeTo(3.5, 1e-10));
      expect(gradResult.simulatedGpa, closeTo(3.75, 1e-10));
      expect(gradResult.simulatedCredits, 4.0);
    });
  });
}
