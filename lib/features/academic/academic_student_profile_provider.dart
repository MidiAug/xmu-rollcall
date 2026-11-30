import 'dart:convert';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:xmu_rollcall/app/providers.dart';
import 'package:xmu_rollcall/features/academic/academic_access.dart';
import 'package:xmu_rollcall/features/academic/academic_session.dart';
import 'package:xmu_rollcall/features/auth/auth_controller.dart';
import 'academic_student_profile.dart';
export 'academic_student_profile.dart';

String academicStudentProfileKey(int uid) => 'academic_student_profile_v1_$uid';
const academicStudentProfileCacheVersion = AcademicStudentProfile.cacheVersion;
final academicStudentProfileClockProvider = Provider<DateTime Function()>(
  (ref) => DateTime.now,
);
final academicStudentProfileReaderProvider =
    Provider<AcademicStudentProfileReader Function()>((ref) {
      final create = ref.watch(academicSessionFactoryProvider);
      return () => AcademicStudentProfileReader(create());
    });
final academicStudentProfileProvider = AsyncNotifierProvider.autoDispose
    .family<AcademicStudentProfileNotifier, AcademicStudentProfile?, int>(
      AcademicStudentProfileNotifier.new,
    );

class AcademicStudentProfileNotifier
    extends AutoDisposeFamilyAsyncNotifier<AcademicStudentProfile?, int> {
  int _revision = 0;
  Future<AcademicStudentProfile>? _flight;
  Future<void>? _backgroundRefresh;
  String? warning;

  /// Completes after a stale cache's background refresh has settled.
  Future<void>? get backgroundRefresh => _backgroundRefresh;

  @override
  Future<AcademicStudentProfile?> build(int uid) async {
    final revision = ++_revision;
    _flight = null;
    _backgroundRefresh = null;
    warning = null;
    ref.onDispose(() => _revision++);
    final auth = ref.watch(authControllerProvider);
    if (!auth.isSignedIn || auth.profile!.id != uid) return null;
    final store = ref.read(secureStoreProvider);
    final raw = await store.read(academicStudentProfileKey(uid));
    if (revision != _revision) return null;
    if (raw != null) {
      try {
        final json = jsonDecode(raw) as Map<String, dynamic>;
        final cached = AcademicStudentProfile.fromJson(json);
        final rawFetchedAt = json['fetchedAt'];
        final fetchedAt = rawFetchedAt is String
            ? DateTime.tryParse(rawFetchedAt)
            : null;
        final now = ref.read(academicStudentProfileClockProvider)();
        final stale =
            json['version'] != academicStudentProfileCacheVersion ||
            fetchedAt == null ||
            now.isBefore(fetchedAt) ||
            now.difference(fetchedAt) >= const Duration(days: 30);
        if (stale) {
          // Keep the last usable fields visible while refreshing in the background.
          _backgroundRefresh = Future<void>(() async {
            if (revision == _revision) await refresh();
          });
        }
        return cached;
      } catch (_) {
        /* A damaged profile must be re-read, not shown partly. */
      }
    }
    return _load(uid, revision);
  }

  Future<AcademicStudentProfile> _load(int uid, int revision) =>
      _flight ??= _fetch(uid, revision);

  Future<AcademicStudentProfile> _fetch(int uid, int revision) async {
    try {
      final store = ref.read(secureStoreProvider);
      final attemptKey = '${academicStudentProfileKey(uid)}_attempt';
      final last = int.tryParse(await store.read(attemptKey) ?? '');
      final now = ref.read(academicStudentProfileClockProvider)();
      if (last != null && now.millisecondsSinceEpoch - last < 15000) {
        throw const FormatException('刚刚检查过，请稍后再试');
      }
      bool current() =>
          revision == _revision &&
          ref.read(authControllerProvider).profile?.id == uid;
      if (!current()) throw StateError('账号已切换');
      await store.write(attemptKey, '${now.millisecondsSinceEpoch}');
      final identity = await ref.read(academicIdentityResolverProvider)(uid);
      if (!current()) throw StateError('账号已切换');
      if (identity == null) throw const AcademicLoginRequired();
      final reader = ref.read(academicStudentProfileReaderProvider)();
      reader.session.identityGuard = () async =>
          current() && await identity.isCurrent();
      final result = await reader.fetch(uid, identity);
      if (!current() || !await identity.isCurrent()) throw StateError('账号已切换');
      final fetchedAt = ref.read(academicStudentProfileClockProvider)();
      await store.write(
        academicStudentProfileKey(uid),
        jsonEncode({
          ...result.toJson(),
          'version': academicStudentProfileCacheVersion,
          'fetchedAt': fetchedAt.toIso8601String(),
        }),
      );
      if (!current()) throw StateError('账号已切换');
      return result;
    } finally {
      if (revision == _revision) _flight = null;
    }
  }

  Future<void> refresh() async {
    final auth = ref.read(authControllerProvider);
    if (!auth.isSignedIn || auth.profile!.id != arg) return;
    final revision = _revision;
    final previous = state.valueOrNull;
    warning = null;
    state = const AsyncLoading<AcademicStudentProfile?>().copyWithPrevious(
      state,
    );
    try {
      final result = await _load(auth.profile!.id, revision);
      if (revision == _revision) state = AsyncData(result);
    } catch (error, stack) {
      if (revision != _revision) return;
      warning = error is FormatException ? error.message : '暂时无法更新学籍资料，请稍后重试';
      state = previous == null ? AsyncError(error, stack) : AsyncData(previous);
    }
  }
}
