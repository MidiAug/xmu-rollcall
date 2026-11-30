import 'package:xmu_rollcall/features/academic/academic_identity.dart';
import 'package:xmu_rollcall/features/academic/academic_parsing.dart';
import 'package:xmu_rollcall/features/academic/academic_session.dart';

class AcademicStudentProfile {
  static const cacheVersion = 2;
  const AcademicStudentProfile({
    required this.college,
    required this.major,
    this.year,
    this.department = '',
    this.educationLevel = '',
    this.studentCategory = '',
  });
  final String college, major;
  final String department, educationLevel, studentCategory;
  final int? year;
  Map<String, dynamic> toJson() => {
    'version': cacheVersion,
    'college': college,
    'major': major,
    'year': year,
    'department': department,
    'educationLevel': educationLevel,
    'studentCategory': studentCategory,
  };
  factory AcademicStudentProfile.fromJson(Map<String, dynamic> json) =>
      AcademicStudentProfile(
        college: json['college'] as String? ?? '',
        major: json['major'] as String? ?? '',
        year: json['year'] as int?,
        department: json['department'] as String? ?? '',
        educationLevel: json['educationLevel'] as String? ?? '',
        studentCategory: json['studentCategory'] as String? ?? '',
      );
}

/// Reads the academic record itself when available, never grades or exam lists.
class AcademicStudentProfileReader {
  AcademicStudentProfileReader(this.session);
  final AcademicSession session;

  Future<AcademicStudentProfile> fetch(
    int uid,
    AcademicIdentity identity,
  ) async {
    try {
      try {
        await session.connect(
          uid,
          applicationId: '4894740607320750',
          username: identity.username,
          password: identity.password,
          sso: identity.sso,
        );
      } on AcademicApplicationDenied {
        // Undergraduate accounts have a separate application permission scope.
        return await _undergraduate(uid, identity);
      }
      final payload = await session.json(
        '/gsapp/sys/wdxj/modules/wdxj/xsjcxxcx.do',
        data: {'XH': identity.username},
        headers: _headers('/gsapp/sys/wdxj/*default/index.do'),
      );
      final person = _person(payload, 'xsjcxxcx', identity.username);
      await session.persist(uid);
      return AcademicStudentProfile(
        college: academicStudentCollege(person),
        major: _major(person['ZYDM_DISPLAY']),
        year: _year(person['NJDM']),
        department: academicText(person['YXDM_DISPLAY']),
        educationLevel: academicText(person['PYCCDM_DISPLAY']),
        studentCategory: academicText(person['XSLBDM_DISPLAY']),
      );
    } finally {
      session.close();
    }
  }

  Map<String, String> _headers(String path) => {
    'Referer': AcademicSession.jw.resolve(path).toString(),
    'Origin': AcademicSession.jw.origin,
    'X-Requested-With': 'XMLHttpRequest',
  };

  Future<AcademicStudentProfile> _undergraduate(
    int uid,
    AcademicIdentity identity,
  ) async {
    await session.connect(
      uid,
      applicationId: '4768687067472349',
      username: identity.username,
      password: identity.password,
      sso: identity.sso,
    );
    final person = await session.json(
      '/jwapp/sys/studentWdksapApp/modules/wdksap/cxxsjbxx.do',
      data: {},
      headers: _headers('/jwapp/sys/studentWdksapApp/*default/index.do'),
    );
    final base = _person(person, 'cxxsjbxx', identity.username);
    final college = academicStudentCollege(base);
    final major = _major(base['ZYDM_DISPLAY']);
    // Enter the grade application's own role before reading its self-profile.
    await session.persist(uid);
    try {
      await session.connect(
        uid,
        applicationId: '4768574631264620',
        username: identity.username,
        password: identity.password,
        sso: identity.sso,
      );
    } on AcademicApplicationDenied {
      return AcademicStudentProfile(college: college, major: major);
    }
    final gradeHeaders = _headers('/jwapp/sys/cjcx/*default/index.do');
    final role = await session.json(
      '/jwapp/sys/jwpubapp/pub/setJwCommonAppRole.do',
      data: {},
      headers: gradeHeaders,
    );
    if (role['success'] != true && '${role['success']}' != '1') {
      throw const FormatException('学籍信息初始化失败');
    }
    final payload = await session.json(
      '/jwapp/sys/cjcx/modules/cjcx/xsfjcx.do',
      data: {},
      headers: gradeHeaders,
    );
    final enrollment = _person(payload, 'xsfjcx', academicText(base['XH']));
    // NJDM is the explicit cohort code; do not infer from student number or class.
    await session.persist(uid);
    return AcademicStudentProfile(
      college: college,
      major: major,
      year: _year(enrollment['NJDM']),
    );
  }

  int? _year(Object? value) {
    final code = academicText(value);
    return RegExp(r'^(19|20)\d{2}$').hasMatch(code) ? int.parse(code) : null;
  }

  String _major(Object? value) {
    final text = academicText(value);
    // Some applications return the code itself as DISPLAY; it is not a name.
    if (RegExp(r'^\d+$').hasMatch(text)) return '';
    return text.replaceFirst(RegExp(r'^\d{6}\s+'), '');
  }

  Map _person(Map<String, dynamic> payload, String block, String? student) {
    final datas = payload['datas'];
    final node = datas is Map ? datas[block] : null;
    final rows = node is Map ? node['rows'] : null;
    final person = rows is List ? rows.singleOrNull : null;
    if ('${payload['code']}' != '0' ||
        node is! Map ||
        '${node['totalSize']}' != '1' ||
        person is! Map ||
        academicText(person['XH']).isEmpty ||
        (student != null && academicText(person['XH']) != student)) {
      throw const FormatException('学籍信息与登录账号不一致');
    }
    return person;
  }
}
