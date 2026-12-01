import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xmu_rollcall/app/providers.dart';
import 'package:xmu_rollcall/core/cache/course_catalog_store.dart';
import 'package:xmu_rollcall/core/session/session_key.dart';
import 'package:xmu_rollcall/features/assist/assist_controller.dart';
import 'package:xmu_rollcall/features/auth/auth_controller.dart';
import 'package:xmu_rollcall/features/rollcall/course_catalog_providers.dart';
import 'package:xmu_rollcall/features/rollcall/rollcall_account.dart';

import 'courseware_models.dart';
import 'courseware_repository.dart';

/// Disk cache for TronClass courseware & bulletins scoped by `(ownerId, userId, courseId)`.
abstract final class CoursewareDiskCache {
  static const String keyPrefix = 'courseware_v1_';

  static String keyFor({
    required int ownerId,
    required int userId,
    required int courseId,
  }) => '$keyPrefix${ownerId}_${userId}_c_$courseId';

  static Future<CourseContentSnapshot?> read({
    required int ownerId,
    required int userId,
    required int courseId,
  }) async {
    if (ownerId <= 0 || userId <= 0 || courseId <= 0) return null;
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(
      keyFor(ownerId: ownerId, userId: userId, courseId: courseId),
    );
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      return CourseContentSnapshot.fromJson(Map<String, dynamic>.from(decoded));
    } catch (_) {
      return null;
    }
  }

  static Future<void> write({
    required int ownerId,
    required int userId,
    required CourseContentSnapshot snapshot,
  }) async {
    if (ownerId <= 0 || userId <= 0 || snapshot.courseId <= 0) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      keyFor(ownerId: ownerId, userId: userId, courseId: snapshot.courseId),
      jsonEncode(snapshot.toJson()),
    );
  }

  static Future<void> clearAll() async {
    final prefs = await SharedPreferences.getInstance();
    final keys = prefs
        .getKeys()
        .where((k) => k.startsWith(keyPrefix))
        .toList(growable: false);
    for (final key in keys) {
      await prefs.remove(key);
    }
  }
}

enum CoursewareRefreshOutcome { updated, throttled, failed, signedOut }

class CoursewareContentState {
  const CoursewareContentState({
    this.snapshot,
    this.loading = false,
    this.refreshing = false,
    this.error,
    this.lastManualRefreshAt,
  });

  final CourseContentSnapshot? snapshot;
  final bool loading;
  final bool refreshing;
  final Object? error;
  final DateTime? lastManualRefreshAt;

  CoursewareContentState copyWith({
    CourseContentSnapshot? snapshot,
    bool clearSnapshot = false,
    bool? loading,
    bool? refreshing,
    Object? error,
    bool clearError = false,
    DateTime? lastManualRefreshAt,
    bool clearLastManualRefreshAt = false,
  }) {
    return CoursewareContentState(
      snapshot: clearSnapshot ? null : (snapshot ?? this.snapshot),
      loading: loading ?? this.loading,
      refreshing: refreshing ?? this.refreshing,
      error: clearError ? null : (error ?? this.error),
      lastManualRefreshAt: clearLastManualRefreshAt
          ? null
          : (lastManualRefreshAt ?? this.lastManualRefreshAt),
    );
  }
}

/// Active identity tuple for courseware isolation.
class CoursewareIdentity {
  const CoursewareIdentity({
    required this.signedIn,
    required this.ownerId,
    required this.userId,
    required this.assistScope,
  });

  final bool signedIn;
  final int ownerId;
  final int userId;
  final int? assistScope;

  bool get valid => signedIn && ownerId > 0 && userId > 0;

  @override
  bool operator ==(Object other) =>
      other is CoursewareIdentity &&
      other.signedIn == signedIn &&
      other.ownerId == ownerId &&
      other.userId == userId &&
      other.assistScope == assistScope;

  @override
  int get hashCode => Object.hash(signedIn, ownerId, userId, assistScope);
}

final _coursewareIdentityProvider = Provider<CoursewareIdentity>((ref) {
  final auth = ref.watch(authControllerProvider);
  final scope = ref.watch(selectedRollcallAccountProvider);
  final ownerId = auth.profile?.id ?? 0;
  final userId = scope ?? ownerId;
  return CoursewareIdentity(
    signedIn: auth.isSignedIn,
    ownerId: ownerId,
    userId: userId,
    assistScope: scope,
  );
});

final coursewareRepositoryProvider = Provider<CoursewareRepository>((ref) {
  final scope = ref.watch(selectedRollcallAccountProvider);
  return CoursewareRepository(
    http: scope == null
        ? ref.watch(tronHttpClientProvider)
        : ref
              .watch(sessionClientRegistryProvider)
              .forKey(SessionKey.assist(scope)),
  );
});

/// Reuses the sticky [scopedCourseCatalogProvider] without re-fetching all
/// courses on every open.
final coursewareCoursesProvider = FutureProvider<List<CatalogCourse>>((
  ref,
) async {
  final auth = ref.watch(authControllerProvider);
  if (!auth.isSignedIn) return const [];
  final scope = ref.watch(selectedRollcallAccountProvider);
  final catalogProvider = ref.watch(scopedCourseCatalogProvider(scope));
  final catalog = await ref.watch(catalogProvider.future);
  return catalog?.courses ?? const [];
});

/// Currently selected course ID in [CoursewarePage].
final selectedCoursewareCourseIdProvider = StateProvider<int?>((ref) => null);

/// Per-course SWR courseware & bulletins state.
final coursewareContentProvider =
    StateNotifierProvider.family<
      CoursewareContentNotifier,
      CoursewareContentState,
      int
    >((ref, courseId) {
      final identity = ref.watch(_coursewareIdentityProvider);
      final notifier = CoursewareContentNotifier(
        ref: ref,
        courseId: courseId,
        identity: identity,
      );
      unawaited(notifier.loadInitial());
      return notifier;
    });

class CoursewareContentNotifier extends StateNotifier<CoursewareContentState> {
  CoursewareContentNotifier({
    required this.ref,
    required this.courseId,
    required this.identity,
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now,
       super(const CoursewareContentState());

  static const Duration freshFor = Duration(minutes: 20);
  static const Duration manualThrottle = Duration(seconds: 15);

  final Ref ref;
  final int courseId;
  final CoursewareIdentity identity;
  final DateTime Function() _now;

  int _revision = 0;
  final Map<(int, int), Future<CoursewareRefreshOutcome>> _inFlight = {};

  bool _isActive(int revision) =>
      mounted &&
      revision == _revision &&
      ref.read(_coursewareIdentityProvider) == identity;

  /// Loads readable disk cache first; refreshes from network if missing or stale.
  Future<void> loadInitial() async {
    final revision = ++_revision;
    if (!identity.valid || courseId <= 0) {
      if (mounted) {
        state = const CoursewareContentState();
      }
      return;
    }
    state = state.copyWith(loading: state.snapshot == null, clearError: true);

    final cached = await CoursewareDiskCache.read(
      ownerId: identity.ownerId,
      userId: identity.userId,
      courseId: courseId,
    );
    if (!_isActive(revision)) return;

    if (cached != null) {
      state = state.copyWith(
        snapshot: cached,
        loading: false,
        clearError: true,
      );
      final age = _now().difference(cached.fetchedAt);
      if (!age.isNegative && age < freshFor) {
        return;
      }
    }

    await refresh(manual: false, revisionOverride: revision);
  }

  /// Refreshes courseware & bulletins from TronClass.
  ///
  /// Enforces [manualThrottle] on manual refreshes, singleflight per
  /// `(revision, courseId)`, and preserves cached snapshots on failure.
  Future<CoursewareRefreshOutcome> refresh({
    bool manual = true,
    int? revisionOverride,
  }) {
    if (!identity.valid || courseId <= 0) {
      return Future.value(CoursewareRefreshOutcome.signedOut);
    }

    final revision = revisionOverride ?? _revision;
    if (manual) {
      final lastManual = state.lastManualRefreshAt;
      if (lastManual != null) {
        final elapsed = _now().difference(lastManual);
        if (!elapsed.isNegative && elapsed < manualThrottle) {
          return Future.value(CoursewareRefreshOutcome.throttled);
        }
      }
    }

    final key = (revision, courseId);
    final existing = _inFlight[key];
    if (existing != null) return existing;

    final future = _runRefresh(revision: revision, manual: manual);
    _inFlight[key] = future;
    return future.whenComplete(() {
      if (identical(_inFlight[key], future)) {
        _inFlight.remove(key);
      }
    });
  }

  Future<CoursewareRefreshOutcome> _runRefresh({
    required int revision,
    required bool manual,
  }) async {
    final hadSnapshot = state.snapshot != null;
    if (!_isActive(revision)) return CoursewareRefreshOutcome.signedOut;
    state = state.copyWith(
      loading: !hadSnapshot,
      refreshing: hadSnapshot || manual,
      clearError: true,
    );

    try {
      await _ensureAssistSession();
      if (!_isActive(revision)) return CoursewareRefreshOutcome.signedOut;

      final repo = ref.read(coursewareRepositoryProvider);
      final fetched = await repo.fetchCourseContent(courseId);
      if (!_isActive(revision)) return CoursewareRefreshOutcome.signedOut;

      await CoursewareDiskCache.write(
        ownerId: identity.ownerId,
        userId: identity.userId,
        snapshot: fetched,
      );
      if (!_isActive(revision)) return CoursewareRefreshOutcome.signedOut;

      state = state.copyWith(
        snapshot: fetched,
        loading: false,
        refreshing: false,
        clearError: true,
        lastManualRefreshAt: manual ? _now() : state.lastManualRefreshAt,
      );
      return CoursewareRefreshOutcome.updated;
    } catch (error) {
      if (!_isActive(revision)) return CoursewareRefreshOutcome.failed;
      // Preserve previous cached snapshot; never overwrite disk or advance fetchedAt.
      state = state.copyWith(
        loading: false,
        refreshing: false,
        error: error,
      );
      return CoursewareRefreshOutcome.failed;
    }
  }

  Future<void> _ensureAssistSession() async {
    final scope = identity.assistScope;
    if (scope == null) return;
    final identities = ref.read(assistControllerProvider).identities;
    final match = identities.where((a) => a.userId == scope);
    if (match.isEmpty) return;
    final service = await ref.read(assistServiceProvider.future);
    await service.ensureSession(match.first);
  }

  @override
  void dispose() {
    _revision++;
    _inFlight.clear();
    super.dispose();
  }
}
