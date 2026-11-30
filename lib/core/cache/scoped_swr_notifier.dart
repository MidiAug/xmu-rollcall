import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:xmu_rollcall/core/cache/cache_invalidation.dart';
import 'package:xmu_rollcall/core/cache/cache_policy.dart';
import 'package:xmu_rollcall/core/cache/cache_registry.dart';
import 'package:xmu_rollcall/features/browser/browser_session.dart';

/// Cached snapshot returned by [ScopedSwrNotifier.readCache].
class ScopedCacheHit<T> {
  const ScopedCacheHit({
    required this.value,
    required this.fetchedAt,
    this.contentHash,
    this.forceRevalidate = false,
  });

  final T value;
  final DateTime fetchedAt;
  final String? contentHash;

  /// When true, background revalidation runs even if [fetchedAt] is fresh
  /// (e.g., partial room coverage).
  final bool forceRevalidate;
}

/// Shared identity-scoped Stale-While-Revalidate (SWR) base notifier.
///
/// Centralizes:
/// - `BrowserIdentity` generation guards across async boundaries
/// - Singleflight in-flight request coalescing (including cold `build()`)
/// - 15s manual refresh throttle (bypassable after local mutations)
/// - Session-persistent exponential automatic failure backoff (5m -> 15m -> 30m)
/// - Session-persistent unchanged content-hash backoff
/// - Cross-domain [CacheInvalidationBus] subscriptions & [CacheTelemetry]
abstract class ScopedSwrNotifier<T> extends AutoDisposeAsyncNotifier<T> {
  DateTime? fetchedAt;
  bool updating = false;
  String? warning;

  late BrowserIdentity _identity;
  int _revision = 0;
  Future<void>? _flight;
  DateTime? _attempt;
  StreamSubscription<CacheInvalidationEvent>? _busSub;

  @protected
  BrowserIdentity get identity => _identity;

  @protected
  int get currentRevision => _revision;

  @protected
  DateTime? get lastMutationAt => _runtimeOrNull()?.lastMutationAt;

  CacheRuntimeState? _runtimeOrNull() {
    final userId = _identity.userId;
    if (userId == null) return null;
    return ref
        .read(cacheTelemetryProvider)
        .runtimeStateFor(
          domain,
          ownerId: _identity.ownerId,
          userId: userId,
        );
  }

  @protected
  bool isCurrent(int revision) =>
      revision == _revision && ref.read(browserIdentityProvider) == _identity;

  @protected
  DateTime now() => ref.read(cacheClockProvider)();

  @protected
  void clearThrottle() => _attempt = null;

  CacheDomain get domain;

  @protected
  bool get keepAliveOnBuild => true;

  @protected
  Duration get manualThrottle => CachePolicy.manualThrottle;

  @protected
  String get throttleWarning => '请间隔15秒再更新';

  @protected
  bool get emitThrottleWarning => true;

  @protected
  bool get returnValueWhenUnauthenticated => false;

  @protected
  Object unauthenticatedError() => const FormatException('请先登录');

  @protected
  T? unauthenticatedValue() => null;

  @protected
  bool get showLoadingDuringRefresh => true;

  @protected
  void watchExtraDependencies() {}

  @protected
  void onIdentityReset(BrowserIdentity next) {}

  @protected
  void onDisposeResources() {}

  @protected
  Future<ScopedCacheHit<T>?> readCache(BrowserIdentity identity);

  @protected
  Future<T?> prepareBeforeColdFetch(
    int revision,
    BrowserIdentity identity,
  ) async => null;

  @protected
  Future<T> fetchRemote(int revision, BrowserIdentity identity);

  @protected
  Future<void> writeCache(
    int revision,
    BrowserIdentity identity,
    T value,
    DateTime fetchedAt,
  );

  @protected
  void onCacheWritten(
    BrowserIdentity identity,
    T value,
    DateTime fetchedAt,
  ) {}

  @protected
  Duration freshFor(T value, DateTime now);

  @protected
  String? computeContentHash(T value) => null;

  @protected
  String formatError(Object error) =>
      error is FormatException ? error.message : '更新失败，请稍后重试';

  @override
  Future<T> build() async {
    final revision = ++_revision;
    unawaited(_busSub?.cancel());
    _busSub = null;

    _flight = null;
    _attempt = null;
    fetchedAt = null;
    updating = false;
    warning = null;

    if (keepAliveOnBuild) {
      ref.keepAlive();
    }
    _identity = ref.watch(browserIdentityProvider);
    watchExtraDependencies();
    onIdentityReset(_identity);

    final bus = ref.read(cacheInvalidationBusProvider);
    _busSub = bus.streamFor(domain).listen((event) {
      if (!event.refreshActive) {
        if (event.bypassThrottle) {
          _runtimeOrNull()?.resetBackoffAndStreak();
        }
        return;
      }
      if (!isCurrent(revision)) return;
      unawaited(
        refresh(
          automatic: !event.bypassThrottle,
          afterMutation: event.bypassThrottle,
        ),
      );
    });

    ref.onDispose(() {
      _revision++;
      unawaited(_busSub?.cancel());
      _busSub = null;
      onDisposeResources();
    });

    if (_identity.userId == null) {
      if (returnValueWhenUnauthenticated) {
        return unauthenticatedValue() as T;
      }
      throw unauthenticatedError();
    }

    final telemetry = ref.read(cacheTelemetryProvider);
    final runtime = _runtimeOrNull();
    final hit = await readCache(_identity);
    if (!isCurrent(revision)) throw StateError('账号已切换');

    if (hit != null) {
      fetchedAt = hit.fetchedAt;
      if (runtime != null) {
        runtime.lastContentHash =
            hit.contentHash ?? computeContentHash(hit.value);
      }
      final currentNow = now();
      final effectiveTtl = CachePolicy.applyUnchangedBackoff(
        freshFor(hit.value, currentNow),
        runtime?.unchangedStreak ?? 0,
      );
      final isFresh =
          !hit.forceRevalidate &&
          currentNow.difference(hit.fetchedAt) < effectiveTtl;
      if (isFresh) {
        telemetry.recordHit(domain);
        return hit.value;
      }

      telemetry.recordStaleHit(domain);
      final backoffUntil = runtime?.backoffUntil;
      if (backoffUntil != null && currentNow.isBefore(backoffUntil)) {
        telemetry.recordBackoffSkip(domain);
      } else {
        unawaited(
          Future<void>(() async {
            if (isCurrent(revision)) {
              await refresh(automatic: true);
            }
          }),
        );
      }
      return hit.value;
    }

    final prepared = await prepareBeforeColdFetch(revision, _identity);
    if (!isCurrent(revision)) throw StateError('账号已切换');
    if (prepared != null) {
      return prepared;
    }

    _attempt = now();
    final completer = Completer<void>();
    _flight = completer.future;
    try {
      return await _fetchAndPersist(revision, automatic: false);
    } finally {
      if (!completer.isCompleted) {
        completer.complete();
      }
      if (isCurrent(revision) && identical(_flight, completer.future)) {
        _flight = null;
      }
    }
  }

  /// Ensures a currently loaded (`keepAlive: true`) snapshot is still fresh
  /// when a page becomes visible again; triggers background revalidation only
  /// if stale and not in automatic failure backoff.
  Future<void> ensureFresh() {
    if (_identity.userId == null) return Future.value();
    final value = state.valueOrNull;
    final stamp = fetchedAt;
    if (value == null || stamp == null) return Future.value();

    final telemetry = ref.read(cacheTelemetryProvider);
    final runtime = _runtimeOrNull();
    final currentNow = now();
    final effectiveTtl = CachePolicy.applyUnchangedBackoff(
      freshFor(value, currentNow),
      runtime?.unchangedStreak ?? 0,
    );
    if (currentNow.difference(stamp) < effectiveTtl) {
      telemetry.recordHit(domain);
      return Future.value();
    }
    telemetry.recordStaleHit(domain);
    return refresh(automatic: true);
  }

  Future<void> refresh({bool automatic = false, bool afterMutation = false}) {
    if (_identity.userId == null) return Future.value();

    final telemetry = ref.read(cacheTelemetryProvider);
    if (_flight != null) {
      telemetry.recordCoalesced(domain);
      return _flight!;
    }

    final runtime = _runtimeOrNull();
    final currentNow = now();
    final backoffUntil = runtime?.backoffUntil;
    if (automatic &&
        !afterMutation &&
        backoffUntil != null &&
        currentNow.isBefore(backoffUntil)) {
      telemetry.recordBackoffSkip(domain);
      return Future.value();
    }

    if (!automatic &&
        !afterMutation &&
        _attempt != null &&
        currentNow.difference(_attempt!) < manualThrottle) {
      telemetry.recordThrottled(domain);
      if (emitThrottleWarning) {
        warning = throttleWarning;
        if (state.valueOrNull != null) {
          state = AsyncData(state.requireValue);
        }
      }
      return Future.value();
    }

    if (afterMutation) {
      _attempt = null;
      runtime?.resetBackoffAndStreak();
      runtime?.lastMutationAt = currentNow;
    }

    final revision = _revision;
    return _flight = _runRefresh(revision, automatic: automatic).whenComplete(() {
      if (isCurrent(revision)) _flight = null;
    });
  }

  Future<void> _runRefresh(int revision, {required bool automatic}) async {
    final previous = state.valueOrNull;
    _attempt = now();
    updating = true;
    warning = null;
    if (showLoadingDuringRefresh) {
      state = AsyncLoading<T>().copyWithPrevious(state);
    }
    try {
      final next = await _fetchAndPersist(revision, automatic: automatic);
      if (isCurrent(revision)) {
        updating = false;
        state = AsyncData(next);
      }
    } catch (e, st) {
      if (!isCurrent(revision)) return;
      updating = false;
      warning = formatError(e);
      DateTime? nextBackoff;
      final runtime = _runtimeOrNull();
      if (automatic && runtime != null) {
        runtime.consecutiveAutoFailures++;
        final delay = CachePolicy.autoFailureBackoff(
          runtime.consecutiveAutoFailures,
        );
        if (delay > Duration.zero) {
          nextBackoff = now().add(delay);
          runtime.backoffUntil = nextBackoff;
        }
      }
      ref
          .read(cacheTelemetryProvider)
          .recordFetchFailure(domain, at: now(), backoffUntil: nextBackoff);
      state = previous == null ? AsyncError(e, st) : AsyncData(previous);
    }
  }

  Future<T> _fetchAndPersist(int revision, {required bool automatic}) async {
    final startedAt = now();
    final currentIdentity = _identity;
    final next = await fetchRemote(revision, currentIdentity);
    if (!isCurrent(revision)) throw StateError('账号已切换');

    final stamp = now();
    await writeCache(revision, currentIdentity, next, stamp);
    if (!isCurrent(revision)) throw StateError('账号已切换');

    fetchedAt = stamp;
    final runtime = _runtimeOrNull();
    final newHash = computeContentHash(next);
    final prevHash = runtime?.lastContentHash;
    final unchanged =
        newHash != null && prevHash != null && newHash == prevHash;
    if (runtime != null) {
      runtime.lastContentHash = newHash;
      if (unchanged) {
        runtime.unchangedStreak++;
      } else {
        runtime.unchangedStreak = 0;
      }
      runtime.consecutiveAutoFailures = 0;
      runtime.backoffUntil = null;
    }

    final latencyMs = stamp.difference(startedAt).inMilliseconds;
    ref
        .read(cacheTelemetryProvider)
        .recordFetchSuccess(
          domain,
          at: stamp,
          latencyMs: latencyMs < 0 ? 0 : latencyMs,
          unchanged: unchanged,
        );
    onCacheWritten(currentIdentity, next, stamp);
    return next;
  }

  /// Persists and publishes an updated snapshot produced outside [refresh]
  /// (e.g., pagination load-more).
  @protected
  Future<void> publishUpdatedSnapshot(
    int revision,
    T value,
    DateTime stamp,
  ) async {
    if (!isCurrent(revision)) throw StateError('账号已切换');
    await writeCache(revision, _identity, value, stamp);
    if (!isCurrent(revision)) throw StateError('账号已切换');
    fetchedAt = stamp;
    _runtimeOrNull()?.lastContentHash = computeContentHash(value);
    onCacheWritten(_identity, value, stamp);
    state = AsyncData(value);
  }
}
