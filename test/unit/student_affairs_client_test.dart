import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xmu_rollcall/core/cache/cache_policy.dart';
import 'package:xmu_rollcall/core/cache/cache_registry.dart';
import 'package:xmu_rollcall/core/network/rate_limiter.dart';
import 'package:xmu_rollcall/features/academic/academic_access.dart';
import 'package:xmu_rollcall/features/academic/academic_identity.dart';
import 'package:xmu_rollcall/features/browser/browser_session.dart';
import 'package:xmu_rollcall/features/student_affairs/student_affairs_providers.dart';

class _Wire implements HttpClientAdapter {
  final calls = <RequestOptions>[];
  String? casRedirect;
  int? todoStatusOverride;
  Object? Function(RequestOptions)? reply;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? body,
    Future<void>? cancel,
  ) async {
    calls.add(options);
    if (options.uri.host == 'ids.xmu.edu.cn' &&
        options.uri.path == '/authserver/login') {
      return ResponseBody.fromString(
        '',
        302,
        headers: {
          'location': [
            casRedirect ?? 'https://xmuxg.xmu.edu.cn/login/cas/xmu?ticket=ST-1',
          ],
        },
      );
    }
    if (options.uri.path == '/login/cas/xmu') {
      return ResponseBody.fromString(
        '',
        302,
        headers: {
          'location': [casRedirect ?? 'https://xmuxg.xmu.edu.cn/mobile'],
        },
      );
    }
    if (options.uri.path == '/mobile') {
      return ResponseBody.fromString('<html>ok</html>', 200);
    }
    if (options.uri.path == '/api/processEngine/tasks/todo/transfer/page' &&
        todoStatusOverride != null) {
      return ResponseBody.fromString('error', todoStatusOverride!);
    }

    final value =
        reply?.call(options) ??
        switch (options.uri.path) {
          '/table-data/processEngine/myProcessInstances' => {
            'state': true,
            'total': 2,
            'data': [
              {
                'id': 'proc-running',
                'appId': 'app-leave',
                'businessId': 'biz-1001',
                'appName': '请假申请',
                'businessName': '事假审批',
                'currentNode': {
                  'id': 'node-1',
                  'category': 'APPROVE',
                  'name': '辅导员审核',
                  'isAgree': null,
                },
                'status': 'RUNNING',
                'result': null,
                'lastAction': 'submit',
                'lastMessage': '已提交审批',
                'createTime': '2026-11-30 09:00:00',
                'updateTime': '2026-11-30 09:15:00',
              },
              {
                'id': 'proc-ended',
                'appId': 'app-cert',
                'businessId': 'biz-1002',
                'appName': '在校证明办理',
                'businessName': '证明申请',
                'currentNode': {
                  'id': 'node-2',
                  'category': 'END',
                  'name': '已归档',
                  'isAgree': true,
                },
                'status': 'END',
                'result': 'SUCCESS',
                'lastAction': 'agree',
                'lastMessage': '同意办理',
                'createTime': '2026-11-20 10:00:00',
                'updateTime': '2026-11-21 14:30:00',
              },
            ],
          },
          '/api/processEngine/tasks/todo/transfer/page' => {
            'state': true,
            'data': {
              'content': [
                {
                  'id': 'todo-1',
                  'appId': 'app-sign',
                  'appName': '宿舍信息确认',
                  'businessName': '学期信息核对',
                  'nodeName': '本人确认',
                  'createTime': '2026-12-01 08:30:00',
                  'url': '/app/dormConfirm',
                },
              ],
              'totalElements': 1,
              'totalPages': 1,
              'size': 20,
              'number': 0,
            },
          },
          '/api/currentUser/menus' => {
            'state': true,
            'data': [
              {
                'id': 'm-root-2',
                'code': 'CAMPUS_LIFE',
                'name': '日常服务',
                'url': null,
                'level': 1,
                'sort': 2,
                'subMenus': [
                  {
                    'id': 'm-work',
                    'code': 'WORK_STUDY',
                    'name': '勤工助学',
                    'url': '/workStudy/home',
                    'level': 2,
                    'sort': 2,
                    'subMenus': [],
                  },
                  {
                    'id': 'm-mental',
                    'code': 'MENTALITY_RESERVATION',
                    'name': '心理预约',
                    'url': '/mental/reserve',
                    'level': 2,
                    'sort': 1,
                    'subMenus': [],
                  },
                ],
              },
              {
                'id': 'm-msg',
                'code': 'MESSAGE_BOX',
                'name': '消息盒子',
                'url': '/messageBox/myMessage',
                'level': 1,
                'sort': 1,
                'subMenus': [],
              },
            ],
          },
          _ => {'state': true, 'data': []},
        };

    return ResponseBody.fromString(
      value is String ? value : jsonEncode(value),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

class _FakeStudentAffairsClient extends StudentAffairsClient {
  _FakeStudentAffairsClient({required this.onFetch})
    : super(limiter: RateLimiter(minInterval: Duration.zero));

  final Future<StudentAffairsSnapshot> Function() onFetch;
  int fetchCalls = 0;

  @override
  Future<void> connect({
    required String username,
    String? password,
    dynamic sso,
  }) async {}

  @override
  Future<StudentAffairsSnapshot> fetchSnapshot() {
    fetchCalls++;
    return onFetch();
  }
}

void main() {
  group('XMUXG JSON parsers and models', () {
    test('parseXmuxgProcesses parses running, approved, and rejected items', () {
      final parsed = parseXmuxgProcesses({
        'state': true,
        'total': 3,
        'data': [
          {
            'id': 'p1',
            'appId': 'a1',
            'businessId': 'b1',
            'appName': '外出请假',
            'businessName': '请假流程',
            'currentNode': {
              'id': 'n1',
              'category': 'APPROVE',
              'name': '辅导员审批',
              'isAgree': null,
            },
            'status': 'RUNNING',
            'result': null,
            'lastAction': 'submit',
            'lastMessage': '待审核',
            'createTime': '2026-12-01 08:00:00',
            'updateTime': '2026-12-01 08:05:00',
          },
          {
            'id': 'p2',
            'appId': 'a2',
            'businessId': 'b2',
            'appName': '资助申请',
            'businessName': '补助流程',
            'currentNode': {
              'id': 'n2',
              'category': 'END',
              'name': '办结',
              'isAgree': true,
            },
            'status': 'END',
            'result': 'SUCCESS',
            'lastAction': 'agree',
            'lastMessage': '审核通过',
            'createTime': '2026-11-10 10:00:00',
            'updateTime': '2026-11-12 16:00:00',
          },
          {
            'id': 'p3',
            'appId': 'a3',
            'businessId': 'b3',
            'appName': '材料补交',
            'businessName': '材料审批',
            'status': 'END',
            'result': 'REJECT',
            'lastMessage': '附件不清晰',
          },
        ],
      });

      expect(parsed.total, 3);
      expect(parsed.items, hasLength(3));

      expect(parsed.items[0].isRunning, isTrue);
      expect(parsed.items[0].statusLabel, '办理中');
      expect(parsed.items[0].currentNodeName, '辅导员审批');

      expect(parsed.items[1].isRunning, isFalse);
      expect(parsed.items[1].isApproved, isTrue);
      expect(parsed.items[1].statusLabel, '已通过');

      expect(parsed.items[2].isRunning, isFalse);
      expect(parsed.items[2].isRejected, isTrue);
      expect(parsed.items[2].statusLabel, '已驳回');
    });

    test('parseXmuxgTodos parses Spring Page payload', () {
      final parsed = parseXmuxgTodos({
        'state': true,
        'data': {
          'content': [
            {
              'id': 't1',
              'appId': 'app-1',
              'appName': '奖学金评定确认',
              'businessName': '2026学年评定',
              'nodeName': '学生确认',
              'createTime': '2026-12-01 09:00:00',
            },
          ],
          'totalElements': 4,
          'totalPages': 1,
          'size': 20,
          'number': 0,
        },
      });

      expect(parsed.total, 4);
      expect(parsed.items, hasLength(1));
      expect(parsed.items.first.displayTitle, '奖学金评定确认');
      expect(parsed.items.first.nodeName, '学生确认');
    });

    test('parseXmuxgMenus parses nested menu tree sorted by sort field', () {
      final menus = parseXmuxgMenus({
        'state': true,
        'data': [
          {
            'id': '2',
            'code': 'SERVICES',
            'name': '学生服务',
            'level': 1,
            'sort': 2,
            'subMenus': [
              {
                'id': '22',
                'code': 'I_SIGN',
                'name': 'i签到',
                'url': '/iSign/index',
                'level': 2,
                'sort': 2,
                'subMenus': [],
              },
              {
                'id': '21',
                'code': 'WORK_STUDY',
                'name': '勤工助学',
                'url': '/workStudy/home',
                'level': 2,
                'sort': 1,
                'subMenus': [],
              },
            ],
          },
          {
            'id': '1',
            'code': 'MESSAGE_BOX',
            'name': '消息盒子',
            'url': '/messageBox/myMessage',
            'level': 1,
            'sort': 1,
            'subMenus': [],
          },
        ],
      });

      expect(menus.map((m) => m.code), ['MESSAGE_BOX', 'SERVICES']);
      expect(menus[1].subMenus.map((m) => m.code), ['WORK_STUDY', 'I_SIGN']);
      expect(
        menus[0].resolveUri(StudentAffairsClient.origin),
        Uri.parse('https://xmuxg.xmu.edu.cn/messageBox/myMessage'),
      );
    });

    test('StudentAffairsSnapshot JSON round-trip and adaptive TTL', () {
      const activeSnapshot = StudentAffairsSnapshot(
        processes: [
          XmuxgProcessInstance(
            id: 'p1',
            appName: '请假申请',
            currentNodeName: '学院审批',
            status: 'RUNNING',
          ),
        ],
        processTotal: 1,
        todos: [
          XmuxgTodoTask(id: 't1', appName: '信息核对', nodeName: '本人确认'),
        ],
        todoTotal: 1,
        menus: [
          XmuxgMenuItem(
            id: 'm1',
            code: 'MESSAGE_BOX',
            name: '消息盒子',
            url: '/messageBox/myMessage',
          ),
        ],
      );

      final roundTripped = StudentAffairsSnapshot.fromJson(
        jsonDecode(jsonEncode(activeSnapshot.toJson())) as Map<String, dynamic>,
      );
      expect(roundTripped.processes.first.displayTitle, '请假申请');
      expect(roundTripped.processes.first.currentNodeName, '学院审批');
      expect(roundTripped.todos.first.displayTitle, '信息核对');
      expect(roundTripped.findMenuByCode('MESSAGE_BOX')?.name, '消息盒子');
      expect(roundTripped.hasActiveItems, isTrue);
      expect(
        CachePolicy.studentAffairsFreshFor(
          hasActiveItems: roundTripped.hasActiveItems,
        ),
        const Duration(minutes: 5),
      );

      const idleSnapshot = StudentAffairsSnapshot(
        processes: [
          XmuxgProcessInstance(
            id: 'p2',
            appName: '在校证明',
            status: 'END',
            result: 'SUCCESS',
          ),
        ],
        processTotal: 1,
      );
      expect(idleSnapshot.hasActiveItems, isFalse);
      expect(
        CachePolicy.studentAffairsFreshFor(
          hasActiveItems: idleSnapshot.hasActiveItems,
        ),
        const Duration(minutes: 20),
      );
    });
  });

  group('StudentAffairsClient', () {
    late _Wire wire;
    late StudentAffairsClient client;

    setUp(() {
      wire = _Wire();
      client = StudentAffairsClient(
        dio: Dio()..httpClientAdapter = wire,
        limiter: RateLimiter(minInterval: Duration.zero),
      );
    });

    tearDown(() => client.close());

    test('connects via CAS and fetches all three endpoints serially', () async {
      await client.connect(username: '20260000000001');
      final snapshot = await client.fetchSnapshot();

      expect(snapshot.processTotal, 2);
      expect(snapshot.processes, hasLength(2));
      expect(snapshot.todoTotal, 1);
      expect(snapshot.todos, hasLength(1));
      expect(snapshot.menus, hasLength(2));
      expect(snapshot.partialWarnings, isEmpty);
      expect(wire.calls.map((c) => c.uri.path), [
        '/authserver/login',
        '/login/cas/xmu',
        '/mobile',
        '/table-data/processEngine/myProcessInstances',
        '/api/processEngine/tasks/todo/transfer/page',
        '/api/currentUser/menus',
      ]);
    });

    test('tolerates partial secondary endpoint failure', () async {
      wire.todoStatusOverride = 500;
      await client.connect(username: '20260000000001');
      final snapshot = await client.fetchSnapshot();

      expect(snapshot.processes, hasLength(2));
      expect(snapshot.menus, hasLength(2));
      expect(snapshot.todos, isEmpty);
      expect(snapshot.partialWarnings, isNotEmpty);
    });

    test('rejects redirects outside allowlisted hosts', () async {
      wire.casRedirect = 'https://evil.example.com/phish';
      await expectLater(
        client.connect(username: '20260000000001'),
        throwsA(isA<FormatException>()),
      );
    });
  });

  group('StudentAffairsNotifier SWR behavior', () {
    test('serves cached snapshot first and preserves cache on remote failure', () async {
      const identity = (ownerId: 1, userId: 42, assistId: null);
      final cachedAt = DateTime(2026, 12, 1, 8, 0);
      final now = DateTime(2026, 12, 1, 9, 0); // stale (> 20m)

      const cachedSnapshot = StudentAffairsSnapshot(
        processes: [
          XmuxgProcessInstance(
            id: 'cached-1',
            appName: '缓存中的申请',
            status: 'END',
            result: 'SUCCESS',
          ),
        ],
        processTotal: 1,
      );

      SharedPreferences.setMockInitialValues({
        studentAffairsCacheKey(identity): jsonEncode({
          'snapshot': cachedSnapshot.toJson(),
          'fetchedAt': cachedAt.toIso8601String(),
        }),
      });

      final fakeClient = _FakeStudentAffairsClient(
        onFetch: () async => throw const FormatException('学工平台暂时不可用'),
      );

      final container = ProviderContainer(
        overrides: [
          browserIdentityProvider.overrideWithValue(identity),
          cacheClockProvider.overrideWithValue(() => now),
          studentAffairsClientFactoryProvider.overrideWithValue(
            () => fakeClient,
          ),
          academicIdentityResolverProvider.overrideWithValue(
            (uid) async => AcademicIdentity(
              username: '20260000000001',
              isCurrent: () async => true,
            ),
          ),
        ],
      );
      addTearDown(container.dispose);

      final initial = await container.read(studentAffairsProvider.future);
      expect(initial.processes.first.displayTitle, '缓存中的申请');

      // Allow background revalidation to finish and fail gracefully.
      await Future<void>.delayed(const Duration(milliseconds: 50));

      final afterFailure = container.read(studentAffairsProvider);
      expect(fakeClient.fetchCalls, 1);
      expect(afterFailure.valueOrNull?.processes.first.displayTitle, '缓存中的申请');
      expect(
        container.read(studentAffairsProvider.notifier).warning,
        contains('学工平台暂时不可用'),
      );
    });
  });
}
