import 'dart:async';
import 'dart:convert';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xmu_rollcall/app/providers.dart';
import 'package:xmu_rollcall/core/cache/cache_policy.dart';
import 'package:xmu_rollcall/core/cache/cache_registry.dart';
import 'package:xmu_rollcall/core/cache/cache_revisions.dart';
import 'package:xmu_rollcall/core/cache/scoped_swr_notifier.dart';
import 'package:xmu_rollcall/features/academic/academic_access.dart';
import 'package:xmu_rollcall/features/browser/browser_session.dart';
import 'lecture_client.dart';
export 'lecture_client.dart';

String lectureCacheKey(BrowserIdentity v) =>
    'lectures_v1_${v.ownerId}_${v.userId}';
String lectureSessionKey(BrowserIdentity v) =>
    'lecture_session_v1_${v.ownerId}_${v.userId}';

final lectureClientFactoryProvider = Provider<LectureClient Function()>(
  (ref) => LectureClient.new,
);

final lectureProvider =
    AsyncNotifierProvider.autoDispose<LectureNotifier, LecturePage>(
      LectureNotifier.new,
    );

class LectureNotifier extends ScopedSwrNotifier<LecturePage> {
  LectureClient? _client;

  @override
  CacheDomain get domain => CacheDomain.lectures;

  @override
  String formatError(Object error) =>
      error is FormatException ? error.message : '讲座更新失败，请稍后重试';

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
  Future<ScopedCacheHit<LecturePage>?> readCache(
    BrowserIdentity identity,
  ) async {
    final p = await SharedPreferences.getInstance();
    final raw = p.getString(lectureCacheKey(identity));
    if (raw == null) return null;
    try {
      final v = lectureMap(raw);
      final cached = LecturePage.fromCache(lectureMap(v['page']));
      final stamp = DateTime.parse(v['fetchedAt'] as String);
      return ScopedCacheHit(value: cached, fetchedAt: stamp);
    } on FormatException {
      return null;
    } on TypeError {
      return null;
    }
  }

  @override
  Duration freshFor(LecturePage value, DateTime now) =>
      CachePolicy.lecturesFreshFor;

  @override
  String? computeContentHash(LecturePage value) => jsonEncode(value.toJson());

  @override
  Future<LecturePage> fetchRemote(
    int revision,
    BrowserIdentity identity,
  ) async {
    final c = await _connected(revision);
    return c.attended();
  }

  @override
  Future<void> writeCache(
    int revision,
    BrowserIdentity identity,
    LecturePage value,
    DateTime fetchedAt,
  ) async {
    final p = await SharedPreferences.getInstance();
    if (!isCurrent(revision)) throw StateError('账号已切换');
    await p.setString(
      lectureCacheKey(identity),
      jsonEncode({
        'fetchedAt': fetchedAt.toIso8601String(),
        'page': value.toJson(),
      }),
    );
  }

  @override
  void onCacheWritten(
    BrowserIdentity identity,
    LecturePage value,
    DateTime fetchedAt,
  ) {
    ref.read(lectureCacheRevisionProvider.notifier).state++;
  }

  Future<LectureClient> _connected(int r) async {
    final access = await ref.read(academicIdentityResolverProvider)(
      identity.userId!,
    );
    if (!isCurrent(r)) throw StateError('账号已切换');
    if (access?.username == null) throw const FormatException('请重新登录当前账号');
    final c = _client ??= ref.read(lectureClientFactoryProvider)();
    c.identityGuard = () async => isCurrent(r) && await access!.isCurrent();
    final key = await ref
        .read(secureStoreProvider)
        .read(lectureSessionKey(identity));
    if (!isCurrent(r)) throw StateError('账号已切换');
    await c.connect(username: access!.username!, deviceKey: key);
    return c;
  }

  Future<void> acceptAuthorization(String deviceKey) async {
    final r = currentRevision;
    final access = await ref.read(academicIdentityResolverProvider)(
      identity.userId!,
    );
    if (!isCurrent(r)) throw StateError('账号已切换');
    if (access?.username == null) throw const FormatException('请重新登录当前账号');
    final c = ref.read(lectureClientFactoryProvider)();
    c.identityGuard = () async => isCurrent(r) && await access!.isCurrent();
    try {
      await c.connect(username: access!.username!, deviceKey: deviceKey);
      if (!isCurrent(r) || !await access.isCurrent()) throw StateError('账号已切换');
      await ref
          .read(secureStoreProvider)
          .write(lectureSessionKey(identity), deviceKey);
      if (!isCurrent(r)) throw StateError('账号已切换');
      _client?.close();
      _client = null;
      clearThrottle();
    } finally {
      c.close();
    }
    await refresh(afterMutation: true);
  }

  Future<T> run<T>(Future<T> Function(LectureClient) action) async {
    final r = currentRevision;
    final c = await _connected(r);
    final result = await action(c);
    if (!isCurrent(r)) throw StateError('账号已切换');
    return result;
  }
}
