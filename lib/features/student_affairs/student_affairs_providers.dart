import 'dart:convert';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xmu_rollcall/core/cache/cache_policy.dart';
import 'package:xmu_rollcall/core/cache/cache_registry.dart';
import 'package:xmu_rollcall/core/cache/scoped_swr_notifier.dart';
import 'package:xmu_rollcall/features/academic/academic_access.dart';
import 'package:xmu_rollcall/features/browser/browser_session.dart';
import 'student_affairs_client.dart';
export 'student_affairs_client.dart';

String studentAffairsCacheKey(BrowserIdentity v) =>
    'student_affairs_v1_${v.ownerId}_${v.userId}';

final studentAffairsClientFactoryProvider =
    Provider<StudentAffairsClient Function()>(
      (ref) => StudentAffairsClient.new,
    );

final studentAffairsProvider =
    AsyncNotifierProvider.autoDispose<
      StudentAffairsNotifier,
      StudentAffairsSnapshot
    >(StudentAffairsNotifier.new);

class StudentAffairsNotifier extends ScopedSwrNotifier<StudentAffairsSnapshot> {
  StudentAffairsClient? _client;

  @override
  CacheDomain get domain => CacheDomain.studentAffairs;

  @override
  String formatError(Object error) =>
      error is FormatException ? error.message : '学工办事更新失败，请稍后重试';

  @override
  void onIdentityReset(BrowserIdentity next) {
    _client?.close();
    _client = null;
  }

  @override
  void onDisposeResources() {
    _client?.close();
    _client = null;
  }

  @override
  Future<ScopedCacheHit<StudentAffairsSnapshot>?> readCache(
    BrowserIdentity identity,
  ) async {
    final p = await SharedPreferences.getInstance();
    final raw = p.getString(studentAffairsCacheKey(identity));
    if (raw == null) return null;
    try {
      final v = studentAffairsMap(raw);
      final snapshot = StudentAffairsSnapshot.fromJson(
        studentAffairsMap(v['snapshot']),
      );
      final stamp = DateTime.parse(v['fetchedAt'] as String);
      return ScopedCacheHit(value: snapshot, fetchedAt: stamp);
    } on FormatException {
      return null;
    } on TypeError {
      return null;
    }
  }

  @override
  Duration freshFor(StudentAffairsSnapshot value, DateTime now) =>
      CachePolicy.studentAffairsFreshFor(hasActiveItems: value.hasActiveItems);

  @override
  String? computeContentHash(StudentAffairsSnapshot value) =>
      jsonEncode(value.toJson());

  @override
  Future<StudentAffairsSnapshot> fetchRemote(
    int revision,
    BrowserIdentity identity,
  ) async {
    final c = await _connected(revision);
    return c.fetchSnapshot();
  }

  @override
  Future<void> writeCache(
    int revision,
    BrowserIdentity identity,
    StudentAffairsSnapshot value,
    DateTime fetchedAt,
  ) async {
    final p = await SharedPreferences.getInstance();
    if (!isCurrent(revision)) throw StateError('账号已切换');
    await p.setString(
      studentAffairsCacheKey(identity),
      jsonEncode({
        'snapshot': value.toJson(),
        'fetchedAt': fetchedAt.toIso8601String(),
      }),
    );
  }

  Future<StudentAffairsClient> _connected(int revision) async {
    final access = await ref.read(academicIdentityResolverProvider)(
      identity.userId!,
    );
    if (!isCurrent(revision)) throw StateError('账号已切换');
    if (access == null || access.username == null) {
      throw const FormatException('请重新登录所选账号以连接学工平台');
    }
    final c = _client ??= ref.read(studentAffairsClientFactoryProvider)();
    c.identityGuard = () async =>
        isCurrent(revision) && await access.isCurrent();
    await c.connect(
      username: access.username!,
      password: access.password,
      sso: access.sso,
    );
    if (!isCurrent(revision) || !await access.isCurrent()) {
      throw StateError('账号已切换');
    }
    return c;
  }
}
