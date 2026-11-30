import 'dart:async';
import 'dart:convert';
import 'package:cookie_jar/cookie_jar.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xmu_rollcall/app/providers.dart';
import 'package:xmu_rollcall/core/storage/secure_store.dart';
import 'package:xmu_rollcall/features/academic/academic_access.dart';
import 'package:xmu_rollcall/features/academic/academic_identity.dart';
import 'package:xmu_rollcall/features/academic/academic_session.dart';
import 'package:xmu_rollcall/features/academic/academic_student_profile_provider.dart';
import 'package:xmu_rollcall/features/auth/auth_controller.dart';
import 'package:xmu_rollcall/features/auth/auth_models.dart';
import 'package:xmu_rollcall/features/auth/auth_repository.dart';
import 'package:xmu_rollcall/features/rollcall/rollcall_account.dart';

class _Session extends AcademicSession {
  _Session() : super(store: SecureStore.memory());
  final requests = <String>[];
  String student = 'fixture-student', year = '2024';
  bool graduate = true, denySupplement = false, codedNames = false;
  bool closed = false;
  @override
  Future<void> connect(
    int uid, {
    required String applicationId,
    CookieJar? sso,
    String? username,
    String? password,
  }) async {
    requests.add(applicationId);
    if ((!graduate && applicationId == '4894740607320750') ||
        (denySupplement && applicationId == '4768574631264620')) {
      throw const AcademicApplicationDenied();
    }
  }

  @override
  Future<Map<String, dynamic>> json(
    String path, {
    Map<String, dynamic>? data,
    Map<String, dynamic>? headers,
  }) async {
    requests.add(path);
    if (path.endsWith('setJwCommonAppRole.do')) return {'success': true};
    final enrollment = path.endsWith('xsfjcx.do');
    final block = path.endsWith('xsjcxxcx.do')
        ? 'xsjcxxcx'
        : enrollment
        ? 'xsfjcx'
        : 'cxxsjbxx';
    return {
      'code': 0,
      'datas': {
        block: {
          'totalSize': 1,
          'rows': [
            {
              'XH': student,
              if (graduate) 'XYDM_DISPLAY': '信息学院',
              if (graduate) 'PYCCDM_DISPLAY': '硕士',
              if (graduate) 'XSLBDM_DISPLAY': '硕士专业学位研究生',
              'YXDM_DISPLAY': graduate ? '人工智能系' : '信息学院',
              'ZYDM_DISPLAY': codedNames ? '085410' : '085410 软件工程',
              if (graduate || enrollment) 'NJDM': year,
            },
          ],
        },
      },
    };
  }

  @override
  Future<void> persist(int uid) async {}
  @override
  void close() {
    closed = true;
    super.close();
  }
}

class _Repo extends Fake implements AuthRepository {}

class _Auth extends AuthController {
  _Auth() : super(_Repo()) {
    switchTo(1);
  }
  void switchTo(int id) => state = AuthState(
    status: AuthStatus.signedIn,
    profile: UserProfile(id: id, name: 'fixture'),
  );
}

class _Reader extends AcademicStudentProfileReader {
  _Reader(this.result) : super(_Session());
  final Completer<AcademicStudentProfile> result;
  int calls = 0;
  @override
  Future<AcademicStudentProfile> fetch(int uid, AcademicIdentity identity) {
    calls++;
    return result.future;
  }
}

void main() {
  final identity = AcademicIdentity(
    username: 'fixture-student',
    isCurrent: () async => true,
  );
  test(
    'graduate master record keeps college distinct from department in one query',
    () async {
      final session = _Session();
      final info = await AcademicStudentProfileReader(
        session,
      ).fetch(1, identity);
      expect(info.college, '信息学院');
      expect(info.major, '软件工程');
      expect(info.year, 2024);
      expect(info.department, '人工智能系');
      expect(info.educationLevel, '硕士');
      expect(info.studentCategory, '硕士专业学位研究生');
      final restored = AcademicStudentProfile.fromJson(info.toJson());
      expect(restored.department, info.department);
      expect(restored.educationLevel, info.educationLevel);
      expect(restored.studentCategory, info.studentCategory);
      expect(session.requests, [
        '4894740607320750',
        '/gsapp/sys/wdxj/modules/wdxj/xsjcxxcx.do',
      ]);
      expect(session.closed, true);
    },
  );
  test(
    'undergraduate fallback reads identity responses and no grades/exam lists',
    () async {
      final session = _Session()..graduate = false;
      final info = await AcademicStudentProfileReader(
        session,
      ).fetch(1, identity);
      expect(info.college, '信息学院');
      expect(info.major, '软件工程');
      expect(info.year, 2024);
      expect(session.requests, [
        '4894740607320750',
        '4768687067472349',
        '/jwapp/sys/studentWdksapApp/modules/wdksap/cxxsjbxx.do',
        '4768574631264620',
        '/jwapp/sys/jwpubapp/pub/setJwCommonAppRole.do',
        '/jwapp/sys/cjcx/modules/cjcx/xsfjcx.do',
      ]);
      expect(session.closed, true);
    },
  );
  test(
    'denied supplementary app preserves base fields and code is never a name',
    () async {
      final session = _Session()
        ..graduate = false
        ..denySupplement = true
        ..codedNames = true;
      final info = await AcademicStudentProfileReader(
        session,
      ).fetch(1, identity);
      expect(info.college, '信息学院');
      expect(info.major, isEmpty);
      expect(info.year, isNull);
      expect(session.requests.last, '4768574631264620');
      expect(session.closed, true);
    },
  );
  test('unknown cohort is not inferred from student or class number', () async {
    final session = _Session()..year = '三年级';
    final info = await AcademicStudentProfileReader(session).fetch(1, identity);
    expect(info.year, isNull);
  });
  test('mismatched self-profile is rejected and closes its session', () async {
    final session = _Session()..student = 'other-account';
    await expectLater(
      AcademicStudentProfileReader(session).fetch(1, identity),
      throwsFormatException,
    );
    expect(session.requests, hasLength(2));
    expect(session.closed, true);
  });
  test(
    'account cache belongs to owner, never the selected assist identity',
    () async {
      final auth = _Auth();
      final store = SecureStore.memory({
        academicStudentProfileKey(1): jsonEncode(
          const AcademicStudentProfile(
            college: '本人学院',
            major: '本人专业',
            year: 2024,
          ).toJson(),
        ),
        academicStudentProfileKey(2): jsonEncode(
          const AcademicStudentProfile(
            college: '另一个学院',
            major: '另一个专业',
            year: 2025,
          ).toJson(),
        ),
      });
      final scope = ProviderContainer(
        overrides: [
          secureStoreProvider.overrideWithValue(store),
          authControllerProvider.overrideWith((_) => auth),
          academicIdentityResolverProvider.overrideWithValue(
            (_) async =>
                throw StateError('cached reads cannot resolve credentials'),
          ),
        ],
      );
      addTearDown(scope.dispose);
      final subscription = scope.listen(
        academicStudentProfileProvider(1),
        (_, _) {},
      );
      addTearDown(subscription.close);
      scope.read(selectedRollcallAccountProvider.notifier).state = 2;
      expect(
        (await scope.read(academicStudentProfileProvider(1).future))!.major,
        '本人专业',
      );
      auth.switchTo(2);
      expect(
        (await scope.read(academicStudentProfileProvider(2).future))!.major,
        '另一个专业',
      );
    },
  );
  test(
    'refresh merges requests, preserves cache on failure and enforces short throttle',
    () async {
      final initial = const AcademicStudentProfile(
        college: '信息学院',
        major: '已缓存专业',
        year: 2024,
      );
      final store = SecureStore.memory({
        academicStudentProfileKey(1): jsonEncode(initial.toJson()),
      });
      final reader = _Reader(Completer<AcademicStudentProfile>());
      final scope = ProviderContainer(
        overrides: [
          secureStoreProvider.overrideWithValue(store),
          authControllerProvider.overrideWith((_) => _Auth()),
          academicIdentityResolverProvider.overrideWithValue(
            (_) async => identity,
          ),
          academicStudentProfileReaderProvider.overrideWithValue(() => reader),
        ],
      );
      addTearDown(scope.dispose);
      final subscription = scope.listen(
        academicStudentProfileProvider(1),
        (_, _) {},
      );
      addTearDown(subscription.close);
      expect(
        (await scope.read(academicStudentProfileProvider(1).future))!.major,
        initial.major,
      );
      final notifier = scope.read(academicStudentProfileProvider(1).notifier);
      final first = notifier.refresh();
      final second = notifier.refresh();
      for (var i = 0; i < 20 && reader.calls == 0; i++) {
        await Future<void>.delayed(Duration.zero);
      }
      expect(reader.calls, 1);
      reader.result.completeError(StateError('offline'));
      await Future.wait([first, second]);
      expect(
        scope.read(academicStudentProfileProvider(1)).valueOrNull!.major,
        initial.major,
      );
      expect(
        jsonDecode((await store.read(academicStudentProfileKey(1)))!)['major'],
        initial.major,
      );
      expect(notifier.warning, isNotNull);
      await notifier.refresh();
      expect(reader.calls, 1);
      expect(notifier.warning, '刚刚检查过，请稍后再试');
    },
  );
  test(
    'legacy cache remains visible while the six-field record is fetched once',
    () async {
      final store = SecureStore.memory({
        academicStudentProfileKey(1): jsonEncode({
          'college': '旧学院',
          'major': '旧专业',
          'year': 2024,
        }),
      });
      final reader = _Reader(Completer<AcademicStudentProfile>());
      final scope = ProviderContainer(
        overrides: [
          secureStoreProvider.overrideWithValue(store),
          authControllerProvider.overrideWith((_) => _Auth()),
          academicIdentityResolverProvider.overrideWithValue(
            (_) async => identity,
          ),
          academicStudentProfileReaderProvider.overrideWithValue(() => reader),
        ],
      );
      addTearDown(scope.dispose);
      final subscription = scope.listen(
        academicStudentProfileProvider(1),
        (_, _) {},
      );
      addTearDown(subscription.close);
      expect(
        (await scope.read(academicStudentProfileProvider(1).future))!.college,
        '旧学院',
      );
      for (var i = 0; i < 30 && reader.calls == 0; i++) {
        await Future<void>.delayed(Duration.zero);
      }
      expect(reader.calls, 1);
      expect(scope.read(academicStudentProfileProvider(1)).isLoading, true);
      expect(
        scope.read(academicStudentProfileProvider(1)).valueOrNull!.college,
        '旧学院',
      );
      reader.result.complete(
        const AcademicStudentProfile(
          college: '信息学院',
          major: '软件工程',
          year: 2024,
          department: '计算机科学与技术系',
          educationLevel: '硕士',
          studentCategory: '硕士专业学位研究生',
        ),
      );
      for (
        var i = 0;
        i < 30 &&
            scope
                    .read(academicStudentProfileProvider(1))
                    .valueOrNull
                    ?.department !=
                '计算机科学与技术系';
        i++
      ) {
        await Future<void>.delayed(Duration.zero);
      }
      expect(
        scope
            .read(academicStudentProfileProvider(1))
            .valueOrNull!
            .educationLevel,
        '硕士',
      );
      final saved = jsonDecode(
        (await store.read(academicStudentProfileKey(1)))!,
      );
      expect(saved['version'], AcademicStudentProfile.cacheVersion);
      expect(saved['studentCategory'], '硕士专业学位研究生');
      expect(reader.calls, 1);
    },
  );
  test(
    'in-flight profile cannot publish or cache after owner changes',
    () async {
      final auth = _Auth();
      final store = SecureStore.memory({
        academicStudentProfileKey(2): jsonEncode(
          const AcademicStudentProfile(
            college: '新身份',
            major: '新专业',
            year: 2025,
          ).toJson(),
        ),
      });
      final reader = _Reader(Completer<AcademicStudentProfile>());
      final scope = ProviderContainer(
        overrides: [
          secureStoreProvider.overrideWithValue(store),
          authControllerProvider.overrideWith((_) => auth),
          academicIdentityResolverProvider.overrideWithValue(
            (_) async => identity,
          ),
          academicStudentProfileReaderProvider.overrideWithValue(() => reader),
        ],
      );
      addTearDown(scope.dispose);
      final subscription = scope.listen(
        academicStudentProfileProvider(1),
        (_, _) {},
      );
      addTearDown(subscription.close);
      final old = scope.read(academicStudentProfileProvider(1).future);

      for (var i = 0; i < 20 && reader.calls == 0; i++) {
        await Future<void>.delayed(Duration.zero);
      }
      expect(reader.calls, 1);
      auth.switchTo(2);
      reader.result.complete(
        const AcademicStudentProfile(college: '旧身份', major: '旧专业', year: 2024),
      );
      expect(await old, isNull);
      expect(
        (await scope.read(academicStudentProfileProvider(2).future))!.major,
        '新专业',
      );
      expect(
        scope.read(academicStudentProfileProvider(2)).valueOrNull!.major,
        '新专业',
      );
      expect(await store.read(academicStudentProfileKey(1)), isNull);
    },
  );
}
