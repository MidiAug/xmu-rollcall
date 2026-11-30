import 'dart:async';
import 'dart:convert';
import 'package:cookie_jar/cookie_jar.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xmu_rollcall/app/providers.dart';
import 'package:xmu_rollcall/core/storage/secure_store.dart';
import 'package:xmu_rollcall/features/academic/academic_access.dart';
import 'package:xmu_rollcall/features/academic/academic_identity.dart';
import 'package:xmu_rollcall/features/academic/academic_session.dart';
import 'package:xmu_rollcall/features/academic/academic_progress_provider.dart';
import 'package:xmu_rollcall/features/auth/auth_controller.dart';
import 'package:xmu_rollcall/features/auth/auth_models.dart';
import 'package:xmu_rollcall/features/auth/auth_repository.dart';

Map<String, dynamic> undergraduateFixture({String student = 'fixture'}) => {
  'code': '0',
  'datas': {
    'cxxsscfa': {
      'totalSize': 1,
      'rows': [
        {
          'XH': student,
          'PYFADM': 'fixture-plan',
          'PYFAMC': '测试主修方案',
          'YQXF': '160',
          'WCXF': '122.5',
          'XKXF': 18,
        },
      ],
    },
  },
};
Map<String, dynamic> graduateFixture() => {
  'code': 1,
  'resMap': {
    'bxkwcqk': [
      {
        'XH': 'fixture',
        'KCDM': 'fixture-course',
        'KCMC': '测试培养环节',
        'KCLBDM_DISPLAY': '培养环节',
        'XF': 2,
        'KCSFYX_DISPLAY': '否',
      },
    ],
    'xfwcqk': [
      {'KCLBDM_DISPLAY': '课程学分总计', 'ZDXF': 20, 'WCXF': 15},
      {'KCLBDM_DISPLAY': '学分总计', 'ZDXF': 30, 'WCXF': 21},
    ],
  },
};

class _Session extends AcademicSession {
  _Session({this.graduate = false}) : super(store: SecureStore.memory());
  final bool graduate;
  final calls = <String>[];
  bool closed = false;
  String student = 'fixture';
  bool unavailable = false;
  @override
  Future<void> connect(
    int uid, {
    required String applicationId,
    CookieJar? sso,
    String? username,
    String? password,
  }) async {
    calls.add(applicationId);
    if (unavailable) throw const FormatException('temporary failure');
    if (graduate && applicationId == undergraduateProgressApp) {
      throw const AcademicApplicationDenied();
    }
  }

  @override
  Future<Map<String, dynamic>> json(
    String path, {
    Map<String, dynamic>? data,
    Map<String, dynamic>? headers,
  }) async {
    calls.add(path);
    if (path.endsWith('getCurrentUser.do')) {
      return {
        'code': '0',
        'datas': {
          'getCurrentUser': {'userId': student},
        },
      };
    }
    if (path.endsWith('setJwCommonAppRole.do')) return {'success': true};
    if (path.endsWith('cxxkxnxq.do')) {
      return {
        'code': '0',
        'datas': {
          'cxxkxnxq': {
            'totalSize': 1,
            'rows': [
              {'DM': '2026-2027-1'},
            ],
          },
        },
      };
    }
    expect(data!['XH'], 'fixture');
    if (path.endsWith('cxscfakz.do')) {
      return {
        'code': '0',
        'datas': {
          'cxscfakz': {
            'totalSize': 2,
            'rows': [
              {
                'XH': student,
                'KZH': 'root',
                'FKZH': '-1',
                'KZM': '专业课程',
                'YQXF': 48,
                'WCXF': 36,
                'SFTG': '0',
              },
              {
                'XH': student,
                'KZH': 'child',
                'FKZH': 'root',
                'KZM': '专业必修',
                'YQXF': 48,
                'WCXF': 36,
                'SFTG': '0',
              },
            ],
          },
        },
      };
    }
    if (graduate) return graduateFixture();
    expect(data['SCLBDM'], '04');
    return undergraduateFixture();
  }

  @override
  Future<Response<dynamic>> hop(
    String method,
    Uri uri, {
    Object? data,
    String? contentType,
    Map<String, dynamic>? headers,
  }) async {
    calls.add(uri.path);
    return Response<dynamic>(
      requestOptions: RequestOptions(path: uri.path),
      statusCode: 200,
      data:
          'var pageMeta = ${jsonEncode({
            'params': {'USERID': student},
          })};',
    );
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
  void switchTo(int uid) => state = AuthState(
    status: AuthStatus.signedIn,
    profile: UserProfile(id: uid, name: 'fixture'),
  );
}

class _Reader extends AcademicProgressReader {
  _Reader(this.pending) : super(_Session());
  final Future<AcademicProgressSnapshot> Function() pending;
  @override
  Future<AcademicProgressSnapshot> fetch(
    int uid,
    AcademicIdentity identity,
    DateTime at,
  ) => pending();
}

void main() {
  final at = DateTime(2026, 11, 24);
  final access = AcademicIdentity(
    username: 'fixture',
    isCurrent: () async => true,
  );
  AcademicProgressSnapshot saved() => AcademicProgressSnapshot(
    graduate: false,
    fetchedAt: at,
    credits: parseAcademicProgress(
      undergraduateFixture(),
      graduate: false,
      student: 'fixture',
    ),
  );
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('category hierarchy retains official status and course-count requirements', () {
    final module = {'XH': 'fixture', 'KZH': 'root', 'FKZH': '-1', 'KZM': '任选一门', 'YQXF': 0, 'WCXF': 0, 'SFTG': '0', 'YQMS': 1, 'WCMS': 0};
    final parsed = parseAcademicProgressModules([module], 'fixture', 0).single;
    expect(parsed.satisfied, false); expect(parsed.requiredCourses, 1);
    expect(() => parseAcademicProgressModules([module, module], 'fixture', 0), throwsFormatException);
    expect(() => parseAcademicProgressModules([{...module, 'FKZH': 'root'}], 'fixture', 0), throwsFormatException);
    expect(() => parseAcademicProgressModules([module], 'another', 0), throwsFormatException);
  });
  test('module overview collapses single-child wrappers and flattens pending gaps', () {
    final overview = buildAcademicProgressModuleOverview(const [
      AcademicProgressModule(
        id: 'pro',
        parentId: '-1',
        title: '专业课程',
        requiredCredits: 48,
        completedCredits: 36,
        planIndex: 0,
        satisfied: false,
      ),
      AcademicProgressModule(
        id: 'pro-req',
        parentId: 'pro',
        title: '专业课程（必修）',
        requiredCredits: 48,
        completedCredits: 36,
        planIndex: 0,
        satisfied: false,
      ),
      AcademicProgressModule(
        id: 'pro-dir',
        parentId: 'pro-req',
        title: '专业方向课程',
        requiredCredits: 24,
        completedCredits: 12,
        planIndex: 0,
        satisfied: false,
      ),
      AcademicProgressModule(
        id: 'pro-leaf',
        parentId: 'pro-dir',
        title: '方向选修模块',
        requiredCredits: 12,
        completedCredits: 6,
        planIndex: 0,
        satisfied: false,
      ),
      AcademicProgressModule(
        id: 'pro-core',
        parentId: 'pro-req',
        title: '专业核心课程',
        requiredCredits: 24,
        completedCredits: 24,
        planIndex: 0,
        satisfied: true,
      ),
      AcademicProgressModule(
        id: 'prac',
        parentId: '-1',
        title: '实践教学',
        requiredCredits: 6,
        completedCredits: 4,
        planIndex: 0,
        satisfied: false,
      ),
      AcademicProgressModule(
        id: 'prac-only',
        parentId: 'prac',
        title: '实践教学（必修）',
        requiredCredits: 6,
        completedCredits: 4,
        planIndex: 0,
        satisfied: false,
      ),
      AcademicProgressModule(
        id: 'pe',
        parentId: '-1',
        title: '体育与美育',
        requiredCredits: 2,
        completedCredits: 2,
        planIndex: 0,
        satisfied: false,
        requiredCourses: 2,
        completedCourses: 1,
      ),
      AcademicProgressModule(
        id: 'gen',
        parentId: '-1',
        title: '通识教育课程',
        requiredCredits: 11,
        completedCredits: 11,
        planIndex: 0,
        satisfied: true,
      ),
      AcademicProgressModule(
        id: 'gen-sub',
        parentId: 'gen',
        title: '全校通识课程',
        requiredCredits: 10,
        completedCredits: 10,
        planIndex: 0,
        satisfied: true,
      ),
    ]);
    expect(overview.groups.map((e) => e.root.id).toList(), [
      'pro',
      'prac',
      'pe',
      'gen',
    ]);
    expect(overview.pendingGroupCount, 3);
    // Redundant wrapper pro-req is absorbed; pro flattens dir, leaf, core.
    final pro = overview.groups.first;
    expect(pro.hasPending, true);
    expect(pro.items.map((e) => e.module.id).toList(), [
      'pro-dir',
      'pro-leaf',
      'pro-core',
    ]);
    expect(pro.items[1].pathLabel, '专业方向课程');
    // Single-child identical-stats leaf wrapper prac-only is absorbed completely.
    expect(overview.groups[1].items, isEmpty);
    expect(overview.groups[3].hasPending, false);
    // Flat pending list extracts only leaf gaps sorted by remaining credits then courses.
    expect(overview.pendingItems.map((e) => e.module.id).toList(), [
      'pro-leaf',
      'prac',
      'pe',
    ]);
    expect(overview.pendingItems[0].pathLabel, '专业课程 / 专业方向课程');
    expect(overview.pendingItems[1].pathLabel, '');
    expect(academicProgressRemainingCourses(overview.pendingItems[2].module), 1);
  });
  test('old summary caches remain readable and request a detail upgrade; ordinary stale data uses weekly checks', () {
    final old = AcademicProgressSnapshot.fromJson({...saved().toJson(), 'version': 1});
    expect(old.credits.single.completedCredits, 122.5);
    expect(old.detailsAvailable, false);
    expect(academicProgressRefreshDue(old, at), true);
    expect(academicProgressRefreshDue(saved(), at.add(const Duration(days: 6))), false);
    expect(academicProgressRefreshDue(saved(), at.add(const Duration(days: 7))), true);
  });

  test(
    'undergraduate query checks identity and reads the batch without recalculation',
    () async {
      final session = _Session();
      final snapshot = await AcademicProgressReader(
        session,
      ).fetch(1, access, at);
      expect(snapshot.credits.single.remainingCredits, 37.5);
      expect(snapshot.credits.single.selectedCredits, 18);
      expect(session.calls, [
        undergraduateProgressApp,
        '/jwapp/sys/jwai/api/user/getCurrentUser.do',
        '/jwapp/sys/jwpubapp/pub/setJwCommonAppRole.do',
        '/jwapp/sys/xywccx/modules/xywccx/cxxsscfa.do',
        '/jwapp/sys/xywccx/modules/xywccx/cxxkxnxq.do',
        '/jwapp/sys/xywccx/modules/xywccx/cxscfakz.do',
      ]);
      expect(session.closed, true);
      expect(
        AcademicProgressSnapshot.fromJson(
          snapshot.toJson(),
        ).credits.single.completedCredits,
        122.5,
      );
    },
  );
  test(
    'graduate fallback accepts its observed success code and keeps overlapping totals separate',
    () async {
      final session = _Session(graduate: true);
      final snapshot = await AcademicProgressReader(
        session,
      ).fetch(1, access, at);
      expect(snapshot.graduate, true);
      expect(snapshot.credits.map((e) => e.completedCredits), [15, 21]);
      expect(session.calls, hasLength(4));
      expect(session.closed, true);
    },
  );
  test(
    'identity mismatch and transient failures never query another identity or select another app',
    () async {
      final mismatch = _Session()..student = 'other';
      await expectLater(
        AcademicProgressReader(mismatch).fetch(1, access, at),
        throwsFormatException,
      );
      expect(mismatch.calls, hasLength(2));
      expect(mismatch.closed, true);
      final failure = _Session()..unavailable = true;
      await expectLater(
        AcademicProgressReader(failure).fetch(1, access, at),
        throwsFormatException,
      );
      expect(failure.calls, [undergraduateProgressApp]);
    },
  );
  test(
    'invalid credits, truncated batches and graduate failure codes are rejected',
    () {
      final bad = undergraduateFixture();
      ((bad['datas'] as Map)['cxxsscfa'] as Map)['totalSize'] = 2;
      expect(
        () => parseAcademicProgress(bad, graduate: false, student: 'fixture'),
        throwsFormatException,
      );
      final nan = undergraduateFixture();
      (((nan['datas'] as Map)['cxxsscfa'] as Map)['rows'] as List)
              .single['WCXF'] =
          'NaN';
      expect(
        () => parseAcademicProgress(nan, graduate: false, student: 'fixture'),
        throwsFormatException,
      );
      expect(
        () => parseAcademicProgress(
          {...graduateFixture(), 'code': 0},
          graduate: true,
          student: 'fixture',
        ),
        throwsFormatException,
      );
      expect(
        graduateProgressStudent(
          'var pageMeta = {"params":{"USERID":"fixture"}};',
        ),
        'fixture',
      );
      expect(
        () => graduateProgressStudent('var pageMeta = loadUser();'),
        throwsFormatException,
      );
    },
  );
  test(
    'cached read resolves no credentials; manual failure preserves success time and throttles before login',
    () async {
      SharedPreferences.setMockInitialValues({
        academicProgressCacheKey(1, 1): jsonEncode(saved().toJson()),
      });
      var now = at.add(const Duration(days: 1)), resolves = 0;
      final container = ProviderContainer(
        overrides: [
          secureStoreProvider.overrideWithValue(SecureStore.memory()),
          authControllerProvider.overrideWith((ref) => _Auth()),
          academicProgressClockProvider.overrideWithValue(() => now),
          academicIdentityResolverProvider.overrideWithValue((uid) async {
            resolves++;
            return access;
          }),
          academicProgressReaderProvider.overrideWithValue(
            () => _Reader(() async => throw const FormatException('offline')),
          ),
        ],
      );
      addTearDown(container.dispose);
      final sub = container.listen(academicProgressProvider, (_, _) {});
      addTearDown(sub.close);
      expect(
        (await container.read(academicProgressProvider.future)).fetchedAt,
        at,
      );
      expect(resolves, 0);
      await expectLater(
        container.read(academicProgressProvider.notifier).refresh(),
        throwsFormatException,
      );
      expect(
        container.read(academicProgressProvider).requireValue.fetchedAt,
        at,
      );
      expect(
        container.read(academicProgressProvider.notifier).warning,
        'offline',
      );
      await expectLater(
        container.read(academicProgressProvider.notifier).refresh(),
        throwsFormatException,
      );
      expect(resolves, 1);
      now = now.add(const Duration(seconds: 16));
      await expectLater(
        container.read(academicProgressProvider.notifier).refresh(),
        throwsFormatException,
      );
      expect(resolves, 2);
    },
  );
  test(
    'account switch discards an in-flight result and keeps caches separate',
    () async {
      final auth = _Auth(), pending = Completer<AcademicProgressSnapshot>();
      SharedPreferences.setMockInitialValues({
        academicProgressCacheKey(1, 1): jsonEncode(saved().toJson()),
        academicProgressCacheKey(2, 2): jsonEncode(saved().toJson()),
      });
      final container = ProviderContainer(
        overrides: [
          secureStoreProvider.overrideWithValue(SecureStore.memory()),
          authControllerProvider.overrideWith((ref) => auth),
          academicIdentityResolverProvider.overrideWithValue(
            (uid) async => access,
          ),
          academicProgressReaderProvider.overrideWithValue(
            () => _Reader(() => pending.future),
          ),
        ],
      );
      addTearDown(container.dispose);
      final sub = container.listen(academicProgressProvider, (_, _) {});
      addTearDown(sub.close);
      await container.read(academicProgressProvider.future);
      final refresh = container
          .read(academicProgressProvider.notifier)
          .refresh();
      final rejection = expectLater(refresh, throwsStateError);
      await Future<void>.delayed(Duration.zero);
      auth.switchTo(2);
      await container.read(academicProgressProvider.future);
      pending.complete(saved());
      await rejection;
      final prefs = await SharedPreferences.getInstance();
      expect(
        prefs.getString(academicProgressCacheKey(2, 2)),
        jsonEncode(saved().toJson()),
      );
    },
  );
}
