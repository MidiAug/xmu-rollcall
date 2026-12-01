import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xmu_rollcall/core/cache/cache_policy.dart';
import 'package:xmu_rollcall/features/academic/academic_student_profile_provider.dart';
import 'package:xmu_rollcall/features/auth/auth_controller.dart';

import 'notice_client.dart';
import 'notice_models.dart';
import 'notice_sources.dart';

/// Disk cache prefix for notice lists and article bodies (aligned with CacheRegistry).
const campusNoticesCachePrefix = 'campus_notices_v1_';

/// User subscription preferences prefix — preserved across remote cache clears.
const campusNoticesPrefsPrefix = 'campus_notices_prefs_v1_';
const _subscribedSourcesKey = '${campusNoticesPrefsPrefix}subscribed_sources';

String noticeSourceCacheKey(String sourceId) =>
    '${campusNoticesCachePrefix}src_$sourceId';

const _noticeCacheFreshFor = Duration(minutes: 30);

final campusNoticeClockProvider = Provider<DateTime Function()>(
  (ref) => DateTime.now,
);

final campusNoticeClientProvider = Provider<CampusNoticeClient>(
  (ref) => CampusNoticeClient(),
);

/// Computes the profile-based default subscribed sources from cached student info.
final defaultNoticeSourcesProvider = Provider<Set<String>>((ref) {
  final auth = ref.watch(authControllerProvider);
  final uid = auth.profile?.id;
  if (!auth.isSignedIn || uid == null) {
    return defaultSubscribedSourceIds();
  }
  final profile = ref.watch(academicStudentProfileProvider(uid)).valueOrNull;
  return defaultSubscribedSourceIds(
    college: profile?.college ?? '',
    studentLevel: profile?.educationLevel ?? '',
  );
});

/// Persisted set of subscribed notice source IDs.
final noticeSubscribedSourcesProvider =
    StateNotifierProvider<NoticeSubscribedSourcesController, Set<String>>(
      (ref) => NoticeSubscribedSourcesController(ref),
    );

class NoticeSubscribedSourcesController extends StateNotifier<Set<String>> {
  NoticeSubscribedSourcesController(this._ref)
    : super(_ref.read(defaultNoticeSourcesProvider)) {
    _ref.listen<Set<String>>(defaultNoticeSourcesProvider, (_, next) {
      if (!_hasCustomSelection && mounted) {
        state = Set<String>.unmodifiable(next);
      }
    });
    unawaited(_load());
  }

  final Ref _ref;
  bool _hasCustomSelection = false;

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getStringList(_subscribedSourcesKey);
    if (!mounted) return;
    if (saved != null) {
      final valid = saved.where((id) => noticeSourceById(id) != null).toSet();
      if (valid.isNotEmpty) {
        _hasCustomSelection = true;
        state = Set<String>.unmodifiable(valid);
      }
    }
  }

  Future<void> toggleSource(String sourceId) async {
    if (noticeSourceById(sourceId) == null) return;
    final next = Set<String>.from(state);
    if (next.contains(sourceId)) {
      if (next.length <= 1) return;
      next.remove(sourceId);
    } else {
      next.add(sourceId);
    }
    await setSources(next);
  }

  Future<void> setSources(Set<String> ids) async {
    final valid = ids.where((id) => noticeSourceById(id) != null).toSet();
    if (valid.isEmpty) return;
    _hasCustomSelection = true;
    state = Set<String>.unmodifiable(valid);
    final prefs = await SharedPreferences.getInstance();
    final sorted = valid.toList()..sort();
    await prefs.setStringList(_subscribedSourcesKey, sorted);
  }

  Future<void> resetToDefault() async {
    _hasCustomSelection = false;
    final defaults = _ref.read(defaultNoticeSourcesProvider);
    state = Set<String>.unmodifiable(defaults);
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_subscribedSourcesKey);
  }
}

enum NoticeRefreshOutcome { updated, throttled, partialFailure, failed }

@immutable
class CampusNoticesState {
  const CampusNoticesState({
    this.items = const <CampusNoticeItem>[],
    this.loading = false,
    this.refreshing = false,
    this.lastFetchedAt,
    this.sourceErrors = const <String, String>{},
  });

  final List<CampusNoticeItem> items;
  final bool loading;
  final bool refreshing;
  final DateTime? lastFetchedAt;
  final Map<String, String> sourceErrors;

  CampusNoticesState copyWith({
    List<CampusNoticeItem>? items,
    bool? loading,
    bool? refreshing,
    DateTime? lastFetchedAt,
    Map<String, String>? sourceErrors,
  }) => CampusNoticesState(
    items: items ?? this.items,
    loading: loading ?? this.loading,
    refreshing: refreshing ?? this.refreshing,
    lastFetchedAt: lastFetchedAt ?? this.lastFetchedAt,
    sourceErrors: sourceErrors ?? this.sourceErrors,
  );
}

final campusNoticesProvider =
    StateNotifierProvider<CampusNoticesController, CampusNoticesState>(
      (ref) => CampusNoticesController(ref),
    );

class CampusNoticesController extends StateNotifier<CampusNoticesState> {
  CampusNoticesController(this._ref)
    : super(const CampusNoticesState(loading: true)) {
    _ref.listen<Set<String>>(noticeSubscribedSourcesProvider, (prev, next) {
      if (!setEquals(prev, next)) {
        unawaited(_loadAndRevalidate(next));
      }
    });
    unawaited(_loadAndRevalidate(_ref.read(noticeSubscribedSourcesProvider)));
  }

  final Ref _ref;
  final Map<String, List<CampusNoticeItem>> _bySource =
      <String, List<CampusNoticeItem>>{};
  final Map<String, DateTime> _sourceFetchedAt = <String, DateTime>{};
  DateTime? _lastManualRefresh;
  int _generation = 0;

  Future<void> _loadAndRevalidate(Set<String> sourceIds) async {
    final gen = ++_generation;
    final prefs = await SharedPreferences.getInstance();
    final now = _ref.read(campusNoticeClockProvider)();
    final staleIds = <String>[];

    for (final id in sourceIds) {
      if (!_bySource.containsKey(id)) {
        final cached = _readSourceCache(prefs, id);
        if (cached != null) {
          _bySource[id] = cached.items;
          _sourceFetchedAt[id] = cached.fetchedAt;
        }
      }
      final fetchedAt = _sourceFetchedAt[id];
      final isFresh =
          fetchedAt != null &&
          !now.isBefore(fetchedAt) &&
          now.difference(fetchedAt) < _noticeCacheFreshFor;
      if (!isFresh) {
        staleIds.add(id);
      }
    }

    if (!mounted || gen != _generation) return;
    final cachedMerged = _mergeSources(sourceIds);
    state = state.copyWith(
      items: cachedMerged,
      loading: cachedMerged.isEmpty && staleIds.isNotEmpty,
      lastFetchedAt: _latestFetchedAt(sourceIds),
    );

    if (staleIds.isNotEmpty) {
      await _fetchSources(staleIds, activeSourceIds: sourceIds, gen: gen);
    }
  }

  /// Refreshes all currently subscribed sources concurrently.
  ///
  /// Manual refreshes enforce a 15-second throttle; single-source failures do
  /// not discard cached items or block other sources from updating.
  Future<NoticeRefreshOutcome> refresh({bool manual = true}) async {
    final now = _ref.read(campusNoticeClockProvider)();
    if (manual &&
        _lastManualRefresh != null &&
        !now.isBefore(_lastManualRefresh!) &&
        now.difference(_lastManualRefresh!) < CachePolicy.manualThrottle) {
      return NoticeRefreshOutcome.throttled;
    }
    if (manual) {
      _lastManualRefresh = now;
    }
    final sourceIds = _ref.read(noticeSubscribedSourcesProvider);
    if (sourceIds.isEmpty) return NoticeRefreshOutcome.updated;
    final gen = ++_generation;
    return _fetchSources(
      sourceIds.toList(),
      activeSourceIds: sourceIds,
      gen: gen,
    );
  }

  Future<NoticeRefreshOutcome> _fetchSources(
    List<String> targetIds, {
    required Set<String> activeSourceIds,
    required int gen,
  }) async {
    if (!mounted || gen != _generation) return NoticeRefreshOutcome.updated;
    state = state.copyWith(refreshing: true);

    final client = _ref.read(campusNoticeClientProvider);
    final prefs = await SharedPreferences.getInstance();
    final now = _ref.read(campusNoticeClockProvider)();
    final nextErrors = Map<String, String>.from(state.sourceErrors)
      ..removeWhere((id, _) => !activeSourceIds.contains(id));

    var successCount = 0;
    var failureCount = 0;

    await Future.wait(
      targetIds.map((sourceId) async {
        final source = noticeSourceById(sourceId);
        if (source == null) return;
        try {
          final fetched = await client.fetchNoticeList(source);
          _bySource[sourceId] = fetched;
          _sourceFetchedAt[sourceId] = now;
          nextErrors.remove(sourceId);
          successCount++;
          await _writeSourceCache(prefs, sourceId, fetched, now);
        } catch (err) {
          failureCount++;
          nextErrors[sourceId] = '${source.title}暂不可达';
        }
      }),
    );

    if (!mounted || gen != _generation) return NoticeRefreshOutcome.updated;
    final merged = _mergeSources(activeSourceIds);
    state = state.copyWith(
      items: merged,
      loading: false,
      refreshing: false,
      lastFetchedAt: _latestFetchedAt(activeSourceIds),
      sourceErrors: Map<String, String>.unmodifiable(nextErrors),
    );

    if (failureCount == 0) return NoticeRefreshOutcome.updated;
    if (successCount > 0) return NoticeRefreshOutcome.partialFailure;
    return NoticeRefreshOutcome.failed;
  }

  List<CampusNoticeItem> _mergeSources(Set<String> sourceIds) {
    final merged = <CampusNoticeItem>[];
    for (final id in sourceIds) {
      final list = _bySource[id];
      if (list != null) merged.addAll(list);
    }
    merged.sort((a, b) {
      final da = a.publishedAt;
      final db = b.publishedAt;
      if (da != null && db != null) {
        final cmp = db.compareTo(da);
        if (cmp != 0) return cmp;
      } else if (da != null) {
        return -1;
      } else if (db != null) {
        return 1;
      }
      return a.title.compareTo(b.title);
    });
    return List<CampusNoticeItem>.unmodifiable(merged);
  }

  DateTime? _latestFetchedAt(Set<String> sourceIds) {
    DateTime? latest;
    for (final id in sourceIds) {
      final dt = _sourceFetchedAt[id];
      if (dt != null && (latest == null || dt.isAfter(latest))) {
        latest = dt;
      }
    }
    return latest;
  }

  ({DateTime fetchedAt, List<CampusNoticeItem> items})? _readSourceCache(
    SharedPreferences prefs,
    String sourceId,
  ) {
    final raw = prefs.getString(noticeSourceCacheKey(sourceId));
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      final map = Map<String, dynamic>.from(decoded);
      final fetchedAt = DateTime.tryParse(map['fetchedAt'] as String? ?? '');
      final rawItems = map['items'];
      if (fetchedAt == null || rawItems is! List) return null;
      final items = <CampusNoticeItem>[];
      for (final row in rawItems) {
        if (row is! Map) continue;
        final item = CampusNoticeItem.fromJson(Map<String, dynamic>.from(row));
        if (item != null) items.add(item);
      }
      return (fetchedAt: fetchedAt, items: items);
    } catch (_) {
      return null;
    }
  }

  Future<void> _writeSourceCache(
    SharedPreferences prefs,
    String sourceId,
    List<CampusNoticeItem> items,
    DateTime fetchedAt,
  ) async {
    final payload = jsonEncode(<String, dynamic>{
      'fetchedAt': fetchedAt.toIso8601String(),
      'items': items.map((e) => e.toJson()).toList(),
    });
    await prefs.setString(noticeSourceCacheKey(sourceId), payload);
  }
}

/// In-memory session cache for fetched plain-text article bodies.
final _noticeBodyCacheProvider = Provider<Map<String, String>>(
  (ref) => <String, String>{},
);

/// Fetches and caches plain-text content for a single notice URL.
final noticeBodyProvider = FutureProvider.autoDispose.family<String, String>((
  ref,
  url,
) async {
  final cache = ref.read(_noticeBodyCacheProvider);
  final hit = cache[url];
  if (hit != null && hit.isNotEmpty) return hit;

  final uri = Uri.tryParse(url);
  if (uri == null) {
    throw const FormatException('通知链接无效');
  }
  final body = await ref.read(campusNoticeClientProvider).fetchNoticeBody(uri);
  if (body.isNotEmpty) {
    cache[url] = body;
  }
  return body;
});
