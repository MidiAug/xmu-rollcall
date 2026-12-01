import 'grade_models.dart';

/// Input representation for simulated courses and retake overrides.
enum SimulatedScoreInputMode { score, grade, points }

/// XMU undergraduate letter grades ordered from highest to lowest (厦大教〔2022〕8号).
const List<String> xmuLetterGrades = [
  'A+',
  'A',
  'A-',
  'B+',
  'B',
  'B-',
  'C+',
  'C',
  'C-',
  'D',
  'F',
];

const Map<String, double> _xmuLetterPoints = {
  'A+': 4.0,
  'A': 4.0,
  'A-': 3.7,
  'B+': 3.3,
  'B': 3.0,
  'B-': 2.7,
  'C+': 2.3,
  'C': 2.0,
  'C-': 1.7,
  'D': 1.0,
  'F': 0.0,
};

/// Official XMU undergraduate 4.0 grade point conversion (厦大教〔2022〕8号 表1).
double? xmuUndergraduatePointsForScore(double score) {
  if (!score.isFinite || score < 0 || score > 100) return null;
  if (score >= 90) return 4.0;
  if (score >= 85) return 3.7;
  if (score >= 81) return 3.3;
  if (score >= 78) return 3.0;
  if (score >= 75) return 2.7;
  if (score >= 72) return 2.3;
  if (score >= 68) return 2.0;
  if (score >= 64) return 1.7;
  if (score >= 60) return 1.0;
  return 0.0;
}

/// Official XMU undergraduate letter-to-point mapping (厦大教〔2022〕8号 表1).
double? xmuUndergraduatePointsForLetter(String letter) =>
    _xmuLetterPoints[letter.trim().toUpperCase()];

/// Resolves grade points under the active education rule.
/// Graduate records do not apply the undergraduate percentage/letter table.
double? resolveSimulatedPoints({
  double? numericScore,
  String? letterGrade,
  double? explicitPoints,
  bool graduate = false,
}) {
  if (explicitPoints != null) {
    return explicitPoints.isFinite && explicitPoints >= 0
        ? explicitPoints
        : null;
  }
  if (graduate) return null;
  if (letterGrade != null && letterGrade.trim().isNotEmpty) {
    return xmuUndergraduatePointsForLetter(letterGrade);
  }
  if (numericScore != null) {
    return xmuUndergraduatePointsForScore(numericScore);
  }
  return null;
}

String _formatScoreNumber(double value) => value == value.roundToDouble()
    ? value.toInt().toString()
    : value.toStringAsFixed(1);

/// A hypothetical course added in local GPA simulation.
class SimulatedCourse {
  const SimulatedCourse({
    required this.id,
    required this.title,
    required this.credits,
    this.numericScore,
    this.letterGrade,
    this.explicitPoints,
    this.generalEducation = false,
  });

  final String id;
  final String title;
  final double credits;
  final double? numericScore;
  final String? letterGrade;
  final double? explicitPoints;
  final bool generalEducation;

  double? resolvedPoints({bool graduate = false}) => resolveSimulatedPoints(
    numericScore: numericScore,
    letterGrade: letterGrade,
    explicitPoints: explicitPoints,
    graduate: graduate,
  );

  String displayScore({bool graduate = false}) {
    final letter = letterGrade?.trim().toUpperCase();
    if (!graduate && letter != null && letter.isNotEmpty) return letter;
    if (numericScore != null && numericScore!.isFinite) {
      return _formatScoreNumber(numericScore!);
    }
    final pts = resolvedPoints(graduate: graduate);
    if (pts != null) return '绩点 ${pts.toStringAsFixed(2)}';
    return '未设置';
  }

  SimulatedCourse copyWith({
    String? title,
    double? credits,
    double? numericScore,
    String? letterGrade,
    double? explicitPoints,
    bool? generalEducation,
    bool clearNumericScore = false,
    bool clearLetterGrade = false,
    bool clearExplicitPoints = false,
  }) => SimulatedCourse(
    id: id,
    title: title ?? this.title,
    credits: credits ?? this.credits,
    numericScore: clearNumericScore ? null : (numericScore ?? this.numericScore),
    letterGrade: clearLetterGrade ? null : (letterGrade ?? this.letterGrade),
    explicitPoints: clearExplicitPoints
        ? null
        : (explicitPoints ?? this.explicitPoints),
    generalEducation: generalEducation ?? this.generalEducation,
  );

  GradeRecord toGradeRecord({bool graduate = false}) {
    final points = resolvedPoints(graduate: graduate);
    final letter = letterGrade?.trim().toUpperCase();
    final hasLetter = !graduate && letter != null && letter.isNotEmpty;
    final hasScore = numericScore != null && numericScore!.isFinite;
    return GradeRecord({
      'WID': id,
      'KCM': title.trim().isEmpty ? '预计课程' : title.trim(),
      'XNXQDM': '',
      'XF': credits,
      'JDF': ?points,
      'XSZCJMC': hasLetter
          ? letter
          : hasScore
          ? _formatScoreNumber(numericScore!)
          : points != null
          ? '绩点 ${points.toStringAsFixed(2)}'
          : '未公布',
      if (hasScore) 'ZCJ': numericScore,
      if (hasLetter) 'DJCJMC': letter,
      if (generalEducation) 'KCLBDM_DISPLAY': '通识教育课程',
      'SFYX': '1',
      if (graduate) 'GRADE_SYSTEM': 'graduate',
    });
  }
}

/// Retake / score override for an existing [GradeRecord].
class SimulatedCourseOverride {
  const SimulatedCourseOverride({
    this.numericScore,
    this.letterGrade,
    this.explicitPoints,
  });

  final double? numericScore;
  final String? letterGrade;
  final double? explicitPoints;

  double? resolvedPoints({bool graduate = false}) => resolveSimulatedPoints(
    numericScore: numericScore,
    letterGrade: letterGrade,
    explicitPoints: explicitPoints,
    graduate: graduate,
  );

  String displayScore({bool graduate = false}) {
    final letter = letterGrade?.trim().toUpperCase();
    if (!graduate && letter != null && letter.isNotEmpty) return letter;
    if (numericScore != null && numericScore!.isFinite) {
      return _formatScoreNumber(numericScore!);
    }
    final pts = resolvedPoints(graduate: graduate);
    if (pts != null) return '绩点 ${pts.toStringAsFixed(2)}';
    return '未设置';
  }

  GradeRecord applyTo(GradeRecord original, {bool graduate = false}) {
    final points = resolvedPoints(graduate: graduate);
    final letter = letterGrade?.trim().toUpperCase();
    final hasLetter = !graduate && letter != null && letter.isNotEmpty;
    final hasScore = numericScore != null && numericScore!.isFinite;
    final next = Map<String, dynamic>.from(original.data);
    next.remove('XFJD');
    next.remove('DJCJLXDM');
    next.remove('DJCJLXDM_DISPLAY');
    next.remove('ZCJ');
    next.remove('DJCJMC');
    next['SFYX'] = '1';
    if (points != null) {
      next['JDF'] = points;
    } else {
      next.remove('JDF');
    }
    next['XSZCJMC'] = hasLetter
        ? letter
        : hasScore
        ? _formatScoreNumber(numericScore!)
        : points != null
        ? '绩点 ${points.toStringAsFixed(2)}'
        : original.score;
    if (hasScore) next['ZCJ'] = numericScore;
    if (hasLetter) next['DJCJMC'] = letter;
    if (graduate) next['GRADE_SYSTEM'] = 'graduate';
    return GradeRecord(next);
  }
}

/// Local immutable simulation state: retake overrides + hypothetical added courses.
class GpaSimulationState {
  const GpaSimulationState({
    this.overrides = const {},
    this.addedCourses = const [],
  });

  final Map<String, SimulatedCourseOverride> overrides;
  final List<SimulatedCourse> addedCourses;

  bool get isEmpty => overrides.isEmpty && addedCourses.isEmpty;
  bool get hasChanges => !isEmpty;
  int get changeCount => overrides.length + addedCourses.length;

  GpaSimulationState withOverride(
    String courseId,
    SimulatedCourseOverride override,
  ) => GpaSimulationState(
    overrides: Map.unmodifiable({...overrides, courseId: override}),
    addedCourses: addedCourses,
  );

  GpaSimulationState withoutOverride(String courseId) {
    if (!overrides.containsKey(courseId)) return this;
    final next = Map<String, SimulatedCourseOverride>.from(overrides)
      ..remove(courseId);
    return GpaSimulationState(
      overrides: Map.unmodifiable(next),
      addedCourses: addedCourses,
    );
  }

  GpaSimulationState withAddedCourse(SimulatedCourse course) =>
      GpaSimulationState(
        overrides: overrides,
        addedCourses: List.unmodifiable([...addedCourses, course]),
      );

  GpaSimulationState withUpdatedAddedCourse(SimulatedCourse course) =>
      GpaSimulationState(
        overrides: overrides,
        addedCourses: List.unmodifiable([
          for (final item in addedCourses)
            item.id == course.id ? course : item,
        ]),
      );

  GpaSimulationState withoutAddedCourse(String courseId) => GpaSimulationState(
    overrides: overrides,
    addedCourses: List.unmodifiable(
      addedCourses.where((item) => item.id != courseId),
    ),
  );

  GpaSimulationState reset() => const GpaSimulationState();
}

/// Comparison result between actual grades and simulated grades.
class GpaSimulationResult {
  const GpaSimulationResult({
    required this.actualGpa,
    required this.simulatedGpa,
    required this.delta,
    required this.actualCredits,
    required this.simulatedCredits,
    required this.actualAverage,
    required this.simulatedAverage,
    required this.actualCount,
    required this.simulatedCount,
  });

  final double? actualGpa;
  final double? simulatedGpa;
  final double? delta;
  final double actualCredits;
  final double simulatedCredits;
  final double? actualAverage;
  final double? simulatedAverage;
  final int actualCount;
  final int simulatedCount;
}

/// Computes actual vs simulated GPA using the exact [calculateGpa] algorithm
/// and inclusion rules from [grade_models.dart].
GpaSimulationResult computeSimulatedGpa(
  Iterable<GradeRecord> baseRecords,
  GpaSimulationState simulation, {
  bool graduate = false,
  bool excludeGeneral = false,
  Set<String> excludedIds = const {},
}) {
  final actualIncluded = <GradeRecord>[];
  final simulatedIncluded = <GradeRecord>[];

  for (final record in baseRecords) {
    if (excludedIds.contains(record.id)) continue;
    if (excludeGeneral && record.generalEducation) continue;
    if (record.eligible) {
      actualIncluded.add(record);
    }
    final override = simulation.overrides[record.id];
    if (override != null) {
      final modified = override.applyTo(record, graduate: graduate);
      if (modified.eligible) {
        simulatedIncluded.add(modified);
      }
    } else if (record.eligible) {
      simulatedIncluded.add(record);
    }
  }

  for (final course in simulation.addedCourses) {
    if (excludeGeneral && course.generalEducation) continue;
    final record = course.toGradeRecord(graduate: graduate);
    if (record.eligible) {
      simulatedIncluded.add(record);
    }
  }

  final actual = calculateGpa(actualIncluded);
  final simulated = calculateGpa(simulatedIncluded);
  final delta = actual.gpa != null && simulated.gpa != null
      ? simulated.gpa! - actual.gpa!
      : null;

  return GpaSimulationResult(
    actualGpa: actual.gpa,
    simulatedGpa: simulated.gpa,
    delta: delta,
    actualCredits: actual.credits,
    simulatedCredits: simulated.credits,
    actualAverage: actual.average,
    simulatedAverage: simulated.average,
    actualCount: actualIncluded.length,
    simulatedCount: simulatedIncluded.length,
  );
}
