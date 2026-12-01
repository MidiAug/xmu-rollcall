import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xmu_rollcall/core/cache/cache_invalidation.dart';
import 'package:xmu_rollcall/core/cache/cache_policy.dart';
import 'package:xmu_rollcall/core/cache/cache_registry.dart';
import 'package:xmu_rollcall/core/cache/feature_session_cache.dart';
import 'package:xmu_rollcall/features/github_auth/github_auth_controller.dart';

import 'study_resource_catalog.dart';
import 'study_resource_github_client.dart';
import 'study_resource_models.dart';

/// User preferences prefix — intentionally excluded from remote cache clearing.
const studyResourcePrefsPrefix = 'study_resources_prefs_v1_';
const _favoritesKey = '${studyResourcePrefsPrefix}favorites';
const _mirrorModeKey = '${studyResourcePrefsPrefix}mirror_mode';
const _customMirrorKey = '${studyResourcePrefsPrefix}custom_mirror';

/// Remote disk cache prefix — registered under [CacheDomain.studyResources].
const studyResourceCachePrefix = 'study_resources_v1_';

String studyRepoMetaCacheKey(String repoId) =>
    '${studyResourceCachePrefix}meta_$repoId';

String studyDirectoryCacheKey(String repoId, String branch, String path) {
  final encoded = base64Url.encode(utf8.encode('$branch::$path'));
  return '${studyResourceCachePrefix}tree_${repoId}_$encoded';
}

final studyResourceGithubClientProvider = Provider<StudyResourceGithubClient>(
  (ref) => StudyResourceGithubClient(
    now: ref.watch(cacheClockProvider),
    tokenProvider: () => ref.read(githubAuthControllerProvider).token,
  ),
);

/// Manages persisted favorites and mirror acceleration settings.
final studyResourcePrefsProvider =
    StateNotifierProvider<StudyResourcePrefsController, StudyResourcePrefs>(
      (ref) => StudyResourcePrefsController(),
    );

class StudyResourcePrefsController extends StateNotifier<StudyResourcePrefs> {
  StudyResourcePrefsController() : super(const StudyResourcePrefs()) {
    unawaited(_load());
  }

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    final favs = prefs.getStringList(_favoritesKey)?.toSet() ?? <String>{};
    final modeName = prefs.getString(_mirrorModeKey);
    final mode = StudyMirrorMode.values.firstWhere(
      (m) => m.name == modeName,
      orElse: () => StudyMirrorMode.autoMirror,
    );
    final custom = prefs.getString(_customMirrorKey) ?? '';
    if (!mounted) return;
    state = StudyResourcePrefs(
      favoriteIds: favs,
      mirrorMode: mode,
      customMirrorPrefix: custom,
    );
  }

  Future<void> toggleFavorite(String id) async {
    final next = Set<String>.from(state.favoriteIds);
    if (!next.add(id)) {
      next.remove(id);
    }
    state = state.copyWith(favoriteIds: next);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_favoritesKey, next.toList()..sort());
  }

  Future<void> setMirrorMode(StudyMirrorMode mode) async {
    state = state.copyWith(mirrorMode: mode);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_mirrorModeKey, mode.name);
  }

  Future<void> setCustomMirrorPrefix(String prefix) async {
    final trimmed = prefix.trim();
    state = state.copyWith(customMirrorPrefix: trimmed);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_customMirrorKey, trimmed);
  }
}

/// Holds cached repository metadata keyed by [StudyResourceItem.id].
@immutable
class StudyRepoMetaState {
  const StudyRepoMetaState({
    this.items = const <String, StudyRepoMeta>{},
    this.rateLimitedUntil,
    this.refreshing = false,
  });

  final Map<String, StudyRepoMeta> items;
  final DateTime? rateLimitedUntil;
  final bool refreshing;

  StudyRepoMetaState copyWith({
    Map<String, StudyRepoMeta>? items,
    DateTime? rateLimitedUntil,
    bool clearRateLimit = false,
    bool? refreshing,
  }) => StudyRepoMetaState(
    items: items ?? this.items,
    rateLimitedUntil: clearRateLimit
        ? null
        : (rateLimitedUntil ?? this.rateLimitedUntil),
    refreshing: refreshing ?? this.refreshing,
  );
}

final studyRepoMetaProvider =
    StateNotifierProvider<StudyRepoMetaController, StudyRepoMetaState>(
      (ref) => StudyRepoMetaController(ref),
    );

class StudyRepoMetaController extends StateNotifier<StudyRepoMetaState> {
  StudyRepoMetaController(this._ref) : super(const StudyRepoMetaState()) {
    _sub = _ref
        .read(cacheInvalidationBusProvider)
        .streamFor(CacheDomain.studyResources)
        .listen((_) {
          if (mounted) {
            state = const StudyRepoMetaState();
          }
        });
    unawaited(_loadFromDisk());
  }

  final Ref _ref;
  StreamSubscription<CacheInvalidationEvent>? _sub;
  DateTime? _lastManualRefresh;

  @override
  void dispose() {
    unawaited(_sub?.cancel());
    super.dispose();
  }

  Future<void> _loadFromDisk() async {
    final prefs = await SharedPreferences.getInstance();
    final loaded = <String, StudyRepoMeta>{};
    for (final item in studyResourceCatalog) {
      final raw = prefs.getString(studyRepoMetaCacheKey(item.id));
      if (raw == null || raw.isEmpty) continue;
      try {
        final decoded = jsonDecode(raw);
        if (decoded is Map) {
          final meta = StudyRepoMeta.fromJson(
            Map<String, dynamic>.from(decoded),
          );
          if (meta != null) loaded[item.id] = meta;
        }
      } catch (_) {}
    }
    if (!mounted || loaded.isEmpty) return;
    state = state.copyWith(items: {...loaded, ...state.items});
  }

  /// Refreshes a single repository's metadata respecting TTL and rate limit.
  Future<StudyRepoMeta?> ensureRepoMeta(
    StudyResourceItem item, {
    bool force = false,
  }) async {
    final now = _ref.read(cacheClockProvider)();
    final existing = state.items[item.id];
    if (!force &&
        existing != null &&
        now.difference(existing.fetchedAt) <
            CachePolicy.studyResourcesFreshFor) {
      return existing;
    }
    if (state.rateLimitedUntil != null &&
        now.isBefore(state.rateLimitedUntil!)) {
      return existing;
    }
    try {
      final client = _ref.read(studyResourceGithubClientProvider);
      final fetched = await client.fetchRepoMeta(
        item.owner,
        item.repo,
        etag: existing?.etag,
      );
      final resolved = fetched ??
          (existing != null
              ? StudyRepoMeta(
                  stars: existing.stars,
                  pushedAt: existing.pushedAt,
                  defaultBranch: existing.defaultBranch,
                  etag: existing.etag,
                  fetchedAt: now,
                )
              : null);
      if (resolved == null) return existing;
      await _persist(item.id, resolved);
      if (mounted) {
        state = state.copyWith(
          items: {...state.items, item.id: resolved},
          clearRateLimit: true,
        );
      }
      return resolved;
    } on StudyRateLimitException catch (e) {
      if (mounted) {
        state = state.copyWith(
          rateLimitedUntil: e.resetAt ?? now.add(const Duration(minutes: 15)),
        );
      }
      return existing;
    } catch (_) {
      return existing;
    }
  }

  /// Gently refreshes stale items when user taps manual refresh (15s throttle).
  Future<void> refreshCatalog({bool manual = false}) async {
    final now = _ref.read(cacheClockProvider)();
    if (manual &&
        _lastManualRefresh != null &&
        now.difference(_lastManualRefresh!) < CachePolicy.manualThrottle) {
      return;
    }
    if (state.refreshing) return;
    if (manual) _lastManualRefresh = now;
    state = state.copyWith(refreshing: true);
    try {
      for (final item in studyResourceCatalog) {
        if (!mounted) break;
        final curNow = _ref.read(cacheClockProvider)();
        if (state.rateLimitedUntil != null &&
            curNow.isBefore(state.rateLimitedUntil!)) {
          break;
        }
        await ensureRepoMeta(item, force: manual);
      }
    } finally {
      if (mounted) {
        state = state.copyWith(refreshing: false);
      }
    }
  }

  Future<void> _persist(String id, StudyRepoMeta meta) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(studyRepoMetaCacheKey(id), jsonEncode(meta.toJson()));
  }
}

/// Request key for browsing a repository directory.
@immutable
class StudyDirectoryRequest {
  const StudyDirectoryRequest({
    required this.item,
    required this.branch,
    required this.path,
  });

  final StudyResourceItem item;
  final String branch;
  final String path;

  @override
  bool operator ==(Object other) =>
      other is StudyDirectoryRequest &&
      other.item.id == item.id &&
      other.branch == branch &&
      other.path == path;

  @override
  int get hashCode => Object.hash(item.id, branch, path);
}

/// Snapshot returned to the repository browser page.
@immutable
class StudyDirectoryState {
  const StudyDirectoryState({
    required this.listing,
    this.fromCache = false,
    this.warning,
    this.rateLimited = false,
  });

  final StudyDirectoryListing listing;
  final bool fromCache;
  final String? warning;
  final bool rateLimited;
}

/// Loads a GitHub directory using [FeatureSessionCache] + disk SWR fallback.
Future<StudyDirectoryState> loadStudyDirectory(
  WidgetRef ref,
  StudyDirectoryRequest req, {
  bool forceRefresh = false,
}) async {
  final clock = ref.read(cacheClockProvider);
  final now = clock();
  final cacheKey = studyDirectoryCacheKey(req.item.id, req.branch, req.path);
  final sessionCache = ref.read(featureSessionCacheProvider);
  final disk = await _readDirectoryDisk(cacheKey);

  if (!forceRefresh &&
      disk != null &&
      now.difference(disk.fetchedAt) < CachePolicy.studyRepoTreeFreshFor) {
    return StudyDirectoryState(listing: disk, fromCache: true);
  }

  try {
    final listing = await sessionCache.getOrFetch<StudyDirectoryListing>(
      cacheKey,
      ttl: CachePolicy.studyRepoTreeFreshFor,
      forceRefresh: forceRefresh,
      fetch: () async {
        final client = ref.read(studyResourceGithubClientProvider);
        final fetched = await client.fetchDirectory(
          req.item.owner,
          req.item.repo,
          path: req.path,
          branch: req.branch,
          etag: disk?.etag,
        );
        if (fetched == null && disk != null) {
          return StudyDirectoryListing(
            entries: disk.entries,
            etag: disk.etag,
            fetchedAt: clock(),
          );
        }
        if (fetched == null) {
          throw StateError('无法读取目录内容');
        }
        return fetched;
      },
    );
    await _writeDirectoryDisk(cacheKey, listing);
    return StudyDirectoryState(listing: listing);
  } on StudyRateLimitException catch (e) {
    if (disk != null) {
      return StudyDirectoryState(
        listing: disk,
        fromCache: true,
        rateLimited: true,
        warning: e.toString(),
      );
    }
    rethrow;
  } catch (e) {
    if (disk != null) {
      return StudyDirectoryState(
        listing: disk,
        fromCache: true,
        warning: '暂时无法连接 GitHub，已显示上次缓存的目录',
      );
    }
    rethrow;
  }
}

Future<StudyDirectoryListing?> _readDirectoryDisk(String key) async {
  final prefs = await SharedPreferences.getInstance();
  final raw = prefs.getString(key);
  if (raw == null || raw.isEmpty) return null;
  try {
    final decoded = jsonDecode(raw);
    if (decoded is Map) {
      return StudyDirectoryListing.fromJson(Map<String, dynamic>.from(decoded));
    }
  } catch (_) {}
  return null;
}

Future<void> _writeDirectoryDisk(
  String key,
  StudyDirectoryListing listing,
) async {
  final prefs = await SharedPreferences.getInstance();
  await prefs.setString(key, jsonEncode(listing.toJson()));
}
