import 'dart:async';
import 'dart:convert';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xmu_rollcall/core/cache/cache_revisions.dart';
import 'package:xmu_rollcall/features/auth/auth_controller.dart';
import 'package:xmu_rollcall/features/rollcall/rollcall_account.dart';
import 'package:xmu_rollcall/features/grades/grade_release_policy.dart';
import 'academic_access.dart';
import 'academic_progress.dart';
import 'academic_session.dart';
export 'academic_progress.dart';

String academicProgressCacheKey(int owner, int uid) =>
    'academic_progress_v1_${owner}_$uid';

bool academicProgressRefreshDue(
  AcademicProgressSnapshot snapshot,
  DateTime now,
) {
  if (!snapshot.detailsAvailable) return true;
  final age = now.difference(snapshot.fetchedAt);
  return age >=
      (gradeReleaseWindow(now)
          ? const Duration(hours: 24)
          : const Duration(days: 7));
}

final academicProgressClockProvider = Provider<DateTime Function()>(
  (ref) => DateTime.now,
);
final academicProgressReaderProvider =
    Provider<AcademicProgressReader Function()>((ref) {
      final create = ref.watch(academicSessionFactoryProvider);
      return () => AcademicProgressReader(create());
    });
final academicProgressProvider =
    AsyncNotifierProvider.autoDispose<
      AcademicProgressNotifier,
      AcademicProgressSnapshot
    >(AcademicProgressNotifier.new);

/// Disk-cache-only summary for directory tiles; never triggers network or login.
final academicProgressCachedSummaryProvider =
    FutureProvider.autoDispose<AcademicProgressSnapshot?>((ref) async {
      ref.watch(academicProgressCacheRevisionProvider);
      final auth = ref.watch(authControllerProvider);
      final selected = ref.watch(selectedRollcallAccountProvider);
      if (!auth.isSignedIn || auth.profile == null) return null;
      final owner = auth.profile!.id;
      final uid = selected ?? owner;
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(academicProgressCacheKey(owner, uid));
      if (raw == null) return null;
      try {
        return AcademicProgressSnapshot.fromJson(
          jsonDecode(raw) as Map<String, dynamic>,
        );
      } catch (_) {
        return null;
      }
    });

class AcademicProgressNotifier
    extends AutoDisposeAsyncNotifier<AcademicProgressSnapshot> {
  int _revision = 0;
  late int _owner, _uid;
  AcademicProgressSnapshot? _cache;
  Future<AcademicProgressSnapshot>? _flight;
  bool updating = false;
  String? warning;

  @override
  Future<AcademicProgressSnapshot> build() async {
    final revision = ++_revision;
    ref.onDispose(() => _revision++);
    final auth = ref.watch(authControllerProvider);
    final selected = ref.watch(selectedRollcallAccountProvider);
    if (!auth.isSignedIn || auth.profile == null) {
      throw const FormatException('请先登录');
    }
    _owner = auth.profile!.id;
    _uid = selected ?? _owner;
    _cache = null;
    _flight = null;
    updating = false;
    warning = null;
    final prefs = await SharedPreferences.getInstance();
    if (revision != _revision) throw StateError('账号已切换');
    final raw = prefs.getString(academicProgressCacheKey(_owner, _uid));
    if (raw != null) {
      try {
        final cache = _cache = AcademicProgressSnapshot.fromJson(
          jsonDecode(raw) as Map<String, dynamic>,
        );
        unawaited(
          Future<void>(() async {
            if (revision == _revision) await checkForUpdates();
          }),
        );
        return cache;
      } catch (_) {
        /* Invalid cache must be re-read. */
      }
    }
    final pending = _flight = _fetch(revision, manual: false);
    try {
      return await pending;
    } finally {
      if (revision == _revision) _flight = null;
    }
  }

  Future<AcademicProgressSnapshot> _fetch(
    int revision, {
    required bool manual,
  }) async {
    final owner = _owner, uid = _uid;
    final selected = ref.read(selectedRollcallAccountProvider);
    bool selectedCurrent() =>
        revision == _revision &&
        ref.read(authControllerProvider).profile?.id == owner &&
        ref.read(selectedRollcallAccountProvider) == selected;
    final prefs = await SharedPreferences.getInstance();
    if (!selectedCurrent()) throw StateError('账号已切换');
    final key = academicProgressCacheKey(owner, uid);
    final now = ref.read(academicProgressClockProvider)();
    final stamp = now.millisecondsSinceEpoch;
    final last = prefs.getInt('${key}_attempt'),
        failed = prefs.getInt('${key}_failure');
    if (last != null && stamp - last < 15000) {
      throw const FormatException('请间隔15秒再更新培养进度');
    }
    if (!manual &&
        failed != null &&
        stamp - failed < const Duration(minutes: 30).inMilliseconds) {
      throw const FormatException('上次更新失败，可稍后重试或手动更新');
    }
    await prefs.setInt('${key}_attempt', stamp);
    final access = await ref.read(academicIdentityResolverProvider)(uid);
    if (!selectedCurrent()) throw StateError('账号已切换');
    if (access == null) throw const AcademicLoginRequired('请重新登录所选账号以连接教务');
    Future<bool> current() async =>
        selectedCurrent() && await access.isCurrent();
    if (!await current()) throw StateError('账号已切换');
    final reader = ref.read(academicProgressReaderProvider)();
    reader.session.identityGuard = current;
    try {
      final next = await reader.fetch(uid, access, now);
      if (!await current()) throw StateError('账号已切换');
      if (!await prefs.setString(key, jsonEncode(next.toJson()))) {
        throw StateError('培养进度缓存未能保存');
      }
      if (!await current()) throw StateError('账号已切换');
      await prefs.remove('${key}_failure');
      ref.read(academicProgressCacheRevisionProvider.notifier).state++;
      warning = null;
      return _cache = next;
    } catch (_) {
      if (await current()) await prefs.setInt('${key}_failure', stamp);
      rethrow;
    }
  }

  Future<void> checkForUpdates() async {
    final cache = _cache;
    if (cache == null ||
        !academicProgressRefreshDue(
          cache,
          ref.read(academicProgressClockProvider)(),
        )) {
      return;
    }
    try {
      await refresh(manual: false);
    } catch (_) {
      /* Keep the cached view and warning. */
    }
  }

  Future<void> refresh({bool manual = true}) async {
    if (state.isLoading && !state.hasValue) {
      await future;
      return;
    }
    if (_flight != null) {
      await _flight;
      return;
    }
    final revision = _revision;
    updating = true;
    warning = null;
    state = _cache != null ? AsyncData(_cache!) : const AsyncLoading();
    final next = _flight = _fetch(revision, manual: manual);
    try {
      final result = await next;
      if (revision == _revision) state = AsyncData(result);
    } catch (error, stack) {
      if (revision == _revision) {
        warning = error is FormatException ? error.message : '更新失败，保留上次成功数据';
        state = _cache != null ? AsyncData(_cache!) : AsyncError(error, stack);
      }
      rethrow;
    } finally {
      if (revision == _revision) {
        updating = false;
        _flight = null;
        if (_cache case final cache?) state = AsyncData(cache);
      }
    }
  }
}
