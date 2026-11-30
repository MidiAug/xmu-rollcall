import 'dart:convert';
import 'academic_identity.dart';
import 'academic_session.dart';
import 'academic_progress_details.dart';
export 'academic_progress_details.dart';

const undergraduateProgressApp = '4980269146247992';
const graduateProgressApp = '6493973918958767';

String formatAcademicCredit(double value) => value == value.roundToDouble()
    ? value.toInt().toString()
    : value.toString();

class AcademicCreditProgress {
  const AcademicCreditProgress({
    required this.title,
    required this.requiredCredits,
    required this.completedCredits,
    this.selectedCredits,
    this.calculatedAt = '',
  });
  final String title;
  final double requiredCredits, completedCredits;
  final double? selectedCredits;
  final String calculatedAt;
  double get remainingCredits =>
      (requiredCredits - completedCredits).clamp(0, double.infinity).toDouble();
  Map<String, dynamic> toJson() => {
    'title': title,
    'required': requiredCredits,
    'completed': completedCredits,
    'selected': selectedCredits,
    'calculatedAt': calculatedAt,
  };
  factory AcademicCreditProgress.fromJson(Map<String, dynamic> value) =>
      AcademicCreditProgress(
        title: _name(value['title']),
        requiredCredits: _credits(value['required']),
        completedCredits: _credits(value['completed']),
        selectedCredits: value['selected'] == null
            ? null
            : _credits(value['selected']),
        calculatedAt: value['calculatedAt'] as String? ?? '',
      );
}

class AcademicProgressSnapshot {
  const AcademicProgressSnapshot({
    required this.graduate,
    required this.fetchedAt,
    required this.credits,
    this.modules = const [],
    this.courses = const [],
    this.detailsAvailable = true,
  });
  final bool graduate;
  final DateTime fetchedAt;
  final List<AcademicCreditProgress> credits;
  final List<AcademicProgressModule> modules;
  final List<AcademicProgressCourse> courses;
  final bool detailsAvailable;
  String get applicationId =>
      graduate ? graduateProgressApp : undergraduateProgressApp;
  AcademicCreditProgress? get primaryCredit =>
      credits.isEmpty ? null : (graduate ? credits.last : credits.first);
  Map<String, dynamic> toJson() => {
    'version': 2,
    'graduate': graduate,
    'fetchedAt': fetchedAt.toIso8601String(),
    'credits': credits.map((e) => e.toJson()).toList(),
    'modules': modules.map((e) => e.toJson()).toList(),
    'courses': courses.map((e) => e.toJson()).toList(),
    'detailsAvailable': detailsAvailable,
  };
  factory AcademicProgressSnapshot.fromJson(Map<String, dynamic> value) {
    if (!const [1, 2].contains(value['version']) ||
        value['graduate'] is! bool ||
        value['credits'] is! List) {
      throw const FormatException('培养进度缓存异常');
    }
    return AcademicProgressSnapshot(
      graduate: value['graduate'] as bool,
      fetchedAt: DateTime.parse(value['fetchedAt'] as String),
      credits: (value['credits'] as List)
          .map(
            (e) => AcademicCreditProgress.fromJson(
              Map<String, dynamic>.from(e as Map),
            ),
          )
          .toList(),
      modules: value['version'] == 1
          ? const []
          : (value['modules'] as List)
                .map(
                  (e) => AcademicProgressModule.fromJson(
                    Map<String, dynamic>.from(e as Map),
                  ),
                )
                .toList(),
      courses: value['version'] == 1
          ? const []
          : (value['courses'] as List)
                .map(
                  (e) => AcademicProgressCourse.fromJson(
                    Map<String, dynamic>.from(e as Map),
                  ),
                )
                .toList(),
      detailsAvailable:
          value['version'] == 2 && value['detailsAvailable'] == true,
    );
  }
}

double _credits(Object? value) {
  final number = double.tryParse('$value');
  if (number == null || !number.isFinite || number < 0) {
    throw const FormatException('教务学分格式异常');
  }
  return number;
}

String _name(Object? value) {
  if (value is! String || value.trim().isEmpty) {
    throw const FormatException('教务培养方案名称异常');
  }
  return value.trim();
}

List<Map<String, dynamic>> _rows(Map<String, dynamic> value, String block) {
  final datas = value['datas'];
  final node = datas is Map ? datas[block] : null;
  if ('${value['code']}' != '0' ||
      node is! Map ||
      node['rows'] is! List ||
      int.tryParse('${node['totalSize']}') != (node['rows'] as List).length) {
    throw const FormatException('培养进度响应不完整');
  }
  return (node['rows'] as List).map((row) {
    if (row is! Map) throw const FormatException('培养进度行异常');
    return Map<String, dynamic>.from(row);
  }).toList();
}

List<AcademicCreditProgress> parseAcademicProgress(
  Map<String, dynamic> value, {
  required bool graduate,
  required String student,
}) {
  if (!graduate) {
    return _rows(value, 'cxxsscfa').map((row) {
      if (row['XH'] != student) throw const FormatException('教务身份与所选账号不一致');
      return AcademicCreditProgress(
        title: _name(row['PYFAMC']),
        requiredCredits: _credits(row['YQXF']),
        completedCredits: _credits(row['WCXF']),
        selectedCredits: row['XKXF'] == null ? null : _credits(row['XKXF']),
        calculatedAt: row['CZSJ']?.toString() ?? '',
      );
    }).toList();
  }
  final result = value['resMap'];
  if ('${value['code']}' != '1' ||
      result is! Map ||
      result['xfwcqk'] is! List) {
    throw const FormatException('研究生培养进度格式异常');
  }
  // Rows include overlapping course/overall totals. Keep the official rows separate.
  return (result['xfwcqk'] as List).map((row) {
    if (row is! Map) throw const FormatException('研究生学分行异常');
    return AcademicCreditProgress(
      title: _name(row['KCLBDM_DISPLAY']),
      requiredCredits: _credits(row['ZDXF']),
      completedCredits: _credits(row['WCXF']),
    );
  }).toList();
}

class AcademicProgressReader {
  AcademicProgressReader(this.session);
  final AcademicSession session;
  Future<AcademicProgressSnapshot> fetch(
    int uid,
    AcademicIdentity identity,
    DateTime at,
  ) async {
    var graduate = false;
    Future<void> connect(String application) => session.connect(
      uid,
      applicationId: application,
      username: identity.username,
      password: identity.password,
      sso: identity.sso,
    );
    try {
      try {
        await connect(undergraduateProgressApp);
      } on AcademicApplicationDenied {
        graduate = true;
        await connect(graduateProgressApp);
      }
      final headers = <String, dynamic>{
        'Origin': AcademicSession.jw.origin,
        'Referer': AcademicSession.jw
            .resolve(
              graduate
                  ? '/gsapp/sys/xsczsjcjglappswpu/*default/index.do'
                  : '/jwapp/sys/xywccx/*default/index.do',
            )
            .toString(),
        'X-Requested-With': 'XMLHttpRequest',
      };
      String? student;
      if (graduate) {
        // The JW user API is unavailable in the GS application context. Its own
        // server-rendered metadata supplies USERID without querying another app.
        final response = await session.hop(
          'GET',
          AcademicSession.jw.resolve(
            '/gsapp/sys/xsczsjcjglappswpu/*default/index.do',
          ),
        );
        if (response.statusCode != 200 || response.data is! String) {
          throw const FormatException('研究生教务身份读取失败');
        }
        student = graduateProgressStudent(response.data as String);
      } else {
        final current = await session.json(
          '/jwapp/sys/jwai/api/user/getCurrentUser.do',
          headers: headers,
        );
        final datas = current['datas'];
        final person = datas is Map ? datas['getCurrentUser'] : null;
        if ('${current['code']}' == '0' &&
            person is Map &&
            person['userId'] is String) {
          student = person['userId'] as String;
        }
      }
      if (student == null ||
          student.isEmpty ||
          (identity.username != null && student != identity.username)) {
        throw const FormatException('教务身份与所选账号不一致');
      }
      if (!graduate) {
        final role = await session.json(
          '/jwapp/sys/jwpubapp/pub/setJwCommonAppRole.do',
          data: {},
          headers: headers,
        );
        if (role['success'] != true && '${role['success']}' != '1') {
          throw const FormatException('培养进度初始化失败');
        }
      }
      final payload = await session.json(
        graduate
            ? '/gsapp/sys/xsczsjcjglappswpu/modules/tj/queryTableData.do'
            : '/jwapp/sys/xywccx/modules/xywccx/cxxsscfa.do',
        data: {'XH': student, if (!graduate) 'SCLBDM': '04'},
        headers: headers,
      );
      final credits = parseAcademicProgress(
        payload,
        graduate: graduate,
        student: student,
      );
      final modules = <AcademicProgressModule>[];
      final courses = <AcademicProgressCourse>[];
      if (graduate) {
        final result = payload['resMap'] as Map;
        courses.addAll(
          parseAcademicProgressCourses(result['bxkwcqk'], student),
        );
      } else if (credits.isNotEmpty) {
        const base = '/jwapp/sys/xywccx/modules/xywccx/';
        final semesterPayload = await session.json(
          '${base}cxxkxnxq.do',
          data: {},
          headers: headers,
        );
        final semesters = _rows(semesterPayload, 'cxxkxnxq');
        if (semesters.length != 1) throw const FormatException('培养进度学期不明确');
        final semester = _name(semesters.single['DM']);
        final plans = _rows(payload, 'cxxsscfa');
        for (var index = 0; index < plans.length; index++) {
          final details = await session.json(
            '${base}cxscfakz.do',
            data: {
              'XH': student,
              'SCLBDM': '04',
              'PYFADM': _name(plans[index]['PYFADM']),
              'BYNJDM': '-',
              'PCDM': '-',
              'XNXQDM': semester,
            },
            headers: headers,
          );
          modules.addAll(
            parseAcademicProgressModules(
              _rows(details, 'cxscfakz'),
              student,
              index,
            ),
          );
        }
      }
      await session.persist(uid);
      return AcademicProgressSnapshot(
        graduate: graduate,
        fetchedAt: at,
        credits: credits,
        modules: modules,
        courses: courses,
      );
    } finally {
      session.close();
    }
  }
}

String graduateProgressStudent(String html) {
  final match = RegExp(
    r'\bvar\s+pageMeta\s*=\s*(\{[^\r\n]*\})\s*;',
  ).firstMatch(html);
  if (match == null) throw const FormatException('研究生应用身份格式异常');
  final decoded = jsonDecode(match.group(1)!);
  final params = decoded is Map ? decoded['params'] : null;
  final student = params is Map ? params['USERID'] : null;
  if (student is! String || student.isEmpty) {
    throw const FormatException('研究生应用未提供身份');
  }
  return student;
}
