import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xmu_rollcall/core/cache/cache_invalidation.dart';
import 'package:xmu_rollcall/core/cache/cache_policy.dart';
import 'package:xmu_rollcall/core/cache/cache_registry.dart';
import 'package:xmu_rollcall/core/cache/feature_session_cache.dart';
import 'package:xmu_rollcall/core/cache/scoped_swr_notifier.dart';
import 'package:xmu_rollcall/features/browser/browser_session.dart';

class _TestSwrNotifier extends ScopedSwrNotifier<String> {
  _TestSwrNotifier(this.harness);

  final _TestHarness harness;

  @override
  CacheDomain get domain => CacheDomain.logistics;

  @override
  Future<ScopedCacheHit<String>?> readCache(BrowserIdentity identity) async {
    return harness.disk[identity.userId];
  }

  @override
  Future<String> fetchRemote(int revision, BrowserIdentity identity) async {
    return harness.fetch(identity);
  }

  @override
  Future<void> writeCache(
    int revision,
    BrowserIdentity identity,
    String value,
    DateTime fetchedAt,
  ) async {
    harness.disk[identity.userId!] = ScopedCacheHit(
      value: value,
      fetchedAt: fetchedAt,
    );
  }

  @override
  Duration freshFor(String value, DateTime now) => harness.baseTtl;

  @override
  String? computeContentHash(String value) => value;
}

class _TestHarness {
  final Map<int, ScopedCacheHit<String>> disk = {};
  Duration baseTtl = const Duration(minutes: 10);
  int fetchCalls = 0;
  Future<String> Function(BrowserIdentity identity)? onFetch;

  Future<String> fetch(BrowserIdentity identity) {
    fetchCalls++;
    final handler = onFetch;
    if (handler != null) return handler(identity);
    return Future.value('remote-$fetchCalls');
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('CacheRegistry', () {
    test('registers all remote prefixes and excludes user-entered keys', () {
      final prefixes = CacheRegistry.allRemoteDiskPrefixes;
      expect(
        prefixes,
        containsAll([
          'logistics_v1_',
          'campus_card_v1_',
          'campus_card_rooms_v1_',
          'campus_electricity_v1_',
          'classrooms_v1_',
          'lectures_v1_',
          'lecture_requirement_v1_',
          'life_v1_',
          'academic_schedule_v1_',
          'grades_v1_',
          'exams_v1_',
          'academic_progress_v1_',
          'courseware_v1_',
          'finance_v1_',
          'student_affairs_v1_',
        ]),
      );
      expect(prefixes, isNot(contains('term_start_v1_')));
      expect(prefixes, isNot(contains('local_course_meetings_')));
      expect(prefixes, isNot(contains('saved_locations_')));
      expect(prefixes, isNot(contains('classrooms_prefs_v1_')));
    });
  });

  group('CachePolicy adaptive freshness & backoff', () {
    test('electricityFreshFor adapts to mutation, low balance/kWh, and surplus', () {
      final now = DateTime(2026, 11, 30, 14, 0);
      expect(
        CachePolicy.electricityFreshFor(
          minBalance: 50,
          minKwh: 100,
          lastMutationAt: now.subtract(const Duration(minutes: 5)),
          now: now,
        ),
        const Duration(minutes: 2),
      );
      expect(
        CachePolicy.electricityFreshFor(
          minBalance: 8.5,
          minKwh: 20,
          now: now,
        ),
        const Duration(minutes: 5),
      );
      expect(
        CachePolicy.electricityFreshFor(
          minBalance: 50,
          minKwh: 12,
          now: now,
        ),
        const Duration(minutes: 5),
      );
      expect(
        CachePolicy.electricityFreshFor(
          minBalance: 50,
          minKwh: 100,
          now: now,
        ),
        const Duration(minutes: 30),
      );
    });

    test('campusCardFreshFor adapts to mutation, meal peaks, and off-peak', () {
      final lunch = DateTime(2026, 11, 30, 12, 15);
      final dinner = DateTime(2026, 11, 30, 18, 0);
      final afternoon = DateTime(2026, 11, 30, 15, 0);

      expect(
        CachePolicy.campusCardFreshFor(
          lastMutationAt: afternoon.subtract(const Duration(minutes: 3)),
          now: afternoon,
        ),
        const Duration(minutes: 2),
      );
      expect(CachePolicy.campusCardFreshFor(now: lunch), const Duration(minutes: 3));
      expect(CachePolicy.campusCardFreshFor(now: dinner), const Duration(minutes: 3));
      expect(
        CachePolicy.campusCardFreshFor(now: afternoon),
        const Duration(minutes: 15),
      );
    });

    test('logisticsFreshFor adapts to active repairs', () {
      expect(
        CachePolicy.logisticsFreshFor(hasActiveRepairs: true),
        const Duration(minutes: 5),
      );
      expect(
        CachePolicy.logisticsFreshFor(hasActiveRepairs: false),
        const Duration(minutes: 20),
      );
    });

    test('autoFailureBackoff and applyUnchangedBackoff scale as expected', () {
      expect(CachePolicy.autoFailureBackoff(0), Duration.zero);
      expect(CachePolicy.autoFailureBackoff(1), const Duration(minutes: 5));
      expect(CachePolicy.autoFailureBackoff(2), const Duration(minutes: 15));
      expect(CachePolicy.autoFailureBackoff(3), const Duration(minutes: 30));
      expect(CachePolicy.autoFailureBackoff(5), const Duration(minutes: 30));

      expect(
        CachePolicy.applyUnchangedBackoff(const Duration(minutes: 15), 1),
        const Duration(minutes: 15),
      );
      expect(
        CachePolicy.applyUnchangedBackoff(const Duration(minutes: 15), 2),
        const Duration(minutes: 30),
      );
      expect(
        CachePolicy.applyUnchangedBackoff(
          const Duration(hours: 1, minutes: 30),
          3,
        ),
        const Duration(hours: 2),
      );
    });
  });

  group('ScopedSwrNotifier engine', () {
    late DateTime currentTime;
    late _TestHarness harness;
    late StateProvider<BrowserIdentity> identityProvider;
    late AutoDisposeAsyncNotifierProvider<_TestSwrNotifier, String> testProvider;

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      currentTime = DateTime(2026, 11, 30, 10, 0);
      harness = _TestHarness();
      identityProvider = StateProvider<BrowserIdentity>(
        (ref) => (ownerId: 1, userId: 1, assistId: null),
      );
      testProvider =
          AsyncNotifierProvider.autoDispose<_TestSwrNotifier, String>(
            () => _TestSwrNotifier(harness),
          );
    });

    ProviderContainer makeContainer() => ProviderContainer(
      overrides: [
        cacheClockProvider.overrideWithValue(() => currentTime),
        browserIdentityProvider.overrideWith((ref) => ref.watch(identityProvider)),
      ],
    );

    test('fresh cache serves immediately without network and records hit', () async {
      harness.disk[1] = ScopedCacheHit(
        value: 'cached-v1',
        fetchedAt: currentTime.subtract(const Duration(minutes: 2)),
      );
      final c = makeContainer();
      addTearDown(c.dispose);
      final sub = c.listen(testProvider, (_, _) {});
      addTearDown(sub.close);

      expect(await c.read(testProvider.future), 'cached-v1');
      expect(harness.fetchCalls, 0);
      expect(
        c.read(cacheTelemetryProvider).statsFor(CacheDomain.logistics).cacheHits,
        1,
      );
    });

    test('singleflight coalesces concurrent refreshes and throttles rapid clicks', () async {
      harness.disk[1] = ScopedCacheHit(value: 'cached-v1', fetchedAt: currentTime);
      final gate = Completer<String>();
      harness.onFetch = (_) => gate.future;

      final c = makeContainer();
      addTearDown(c.dispose);
      final sub = c.listen(testProvider, (_, _) {});
      addTearDown(sub.close);
      await c.read(testProvider.future);

      final notifier = c.read(testProvider.notifier);
      final f1 = notifier.refresh();
      final f2 = notifier.refresh();
      gate.complete('fresh-v2');
      await Future.wait([f1, f2]);

      expect(harness.fetchCalls, 1);
      expect(c.read(testProvider).requireValue, 'fresh-v2');
      final stats = c.read(cacheTelemetryProvider).statsFor(CacheDomain.logistics);
      expect(stats.coalescedHits, 1);

      // Rapid click within 15s is throttled.
      await notifier.refresh();
      expect(harness.fetchCalls, 1);
      expect(notifier.warning, '请间隔15秒再更新');
      expect(
        c.read(cacheTelemetryProvider).statsFor(CacheDomain.logistics).throttledSkips,
        1,
      );

      // afterMutation bypasses 15s throttle.
      harness.onFetch = (_) async => 'mutated-v3';
      await notifier.refresh(afterMutation: true);
      expect(harness.fetchCalls, 2);
      expect(c.read(testProvider).requireValue, 'mutated-v3');
    });

    test('automatic failure enters exponential backoff while manual refresh bypasses it', () async {
      harness.disk[1] = ScopedCacheHit(
        value: 'stale-v1',
        fetchedAt: currentTime.subtract(const Duration(minutes: 20)),
      );
      harness.onFetch = (_) async => throw const FormatException('服务维护');

      final c = makeContainer();
      addTearDown(c.dispose);
      final sub = c.listen(testProvider, (_, _) {});
      addTearDown(sub.close);

      // Stale hit returns cached value and triggers 1 automatic revalidation that fails.
      expect(await c.read(testProvider.future), 'stale-v1');
      await Future<void>.delayed(Duration.zero);
      expect(harness.fetchCalls, 1);
      expect(c.read(testProvider).requireValue, 'stale-v1');
      expect(c.read(testProvider.notifier).warning, '服务维护');

      // Within 5m auto-backoff, another automatic refresh is skipped.
      currentTime = currentTime.add(const Duration(minutes: 2));
      await c.read(testProvider.notifier).refresh(automatic: true);
      expect(harness.fetchCalls, 1);
      expect(
        c.read(cacheTelemetryProvider).statsFor(CacheDomain.logistics).backoffSkips,
        1,
      );

      // Manual refresh bypasses auto-backoff and recovers.
      harness.onFetch = (_) async => 'recovered-v2';
      await c.read(testProvider.notifier).refresh();
      expect(harness.fetchCalls, 2);
      expect(c.read(testProvider).requireValue, 'recovered-v2');
    });

    test('unchanged content hash tracks streak and stretches effective TTL', () async {
      harness.disk[1] = ScopedCacheHit(value: 'same', fetchedAt: currentTime);
      harness.onFetch = (_) async => 'same';

      final c = makeContainer();
      addTearDown(c.dispose);
      final sub = c.listen(testProvider, (_, _) {});
      addTearDown(sub.close);
      await c.read(testProvider.future);

      // Two consecutive manual refreshes returning identical content ('same').
      currentTime = currentTime.add(const Duration(seconds: 20));
      await c.read(testProvider.notifier).refresh();
      currentTime = currentTime.add(const Duration(seconds: 20));
      await c.read(testProvider.notifier).refresh();

      final stats = c.read(cacheTelemetryProvider).statsFor(CacheDomain.logistics);
      expect(stats.networkUnchanged, 2);
    });

    test('switching identity mid-flight discards stale write and keeps new identity clean', () async {
      final gate = Completer<String>();
      harness.onFetch = (id) =>
          id.userId == 1 ? gate.future : Future.value('account-2');

      final c = makeContainer();
      addTearDown(c.dispose);
      final sub = c.listen(testProvider, (_, _) {});
      addTearDown(sub.close);

      // Start cold fetch for user 1, then switch to user 2 before completion.
      unawaited(c.read(testProvider.future).catchError((_) => ''));
      await Future<void>.delayed(Duration.zero);
      c.read(identityProvider.notifier).state = (ownerId: 1, userId: 2, assistId: 2);
      expect(await c.read(testProvider.future), 'account-2');

      gate.complete('stale-account-1');
      await Future<void>.delayed(Duration.zero);
      expect(harness.disk[1], isNull);
      expect(harness.disk[2]?.value, 'account-2');
      expect(c.read(testProvider).requireValue, 'account-2');
    });

    test('CacheInvalidationBus triggers refresh on targeted domain', () async {
      harness.disk[1] = ScopedCacheHit(value: 'v1', fetchedAt: currentTime);
      harness.onFetch = (_) async => 'v2-from-bus';

      final c = makeContainer();
      addTearDown(c.dispose);
      final sub = c.listen(testProvider, (_, _) {});
      addTearDown(sub.close);
      expect(await c.read(testProvider.future), 'v1');

      c.read(cacheInvalidationBusProvider).emit(
        CacheInvalidationEvent.logisticsMutated(),
      );
      await Future<void>.delayed(Duration.zero);
      expect(c.read(testProvider).requireValue, 'v2-from-bus');
    });

    test('cold build() coalesces concurrent refresh() via singleflight', () async {
      final gate = Completer<String>();
      harness.onFetch = (_) => gate.future;

      final c = makeContainer();
      addTearDown(c.dispose);
      final sub = c.listen(testProvider, (_, _) {});
      addTearDown(sub.close);

      final buildFuture = c.read(testProvider.future);
      await Future<void>.delayed(Duration.zero);
      final refreshFuture = c.read(testProvider.notifier).refresh();
      gate.complete('cold-v1');
      await Future.wait([buildFuture, refreshFuture]);

      expect(harness.fetchCalls, 1);
      expect(c.read(testProvider).requireValue, 'cold-v1');
      expect(
        c.read(cacheTelemetryProvider).statsFor(CacheDomain.logistics).coalescedHits,
        1,
      );
    });

    test('auto-backoff persists across provider rebuilds and stays identity-isolated', () async {
      harness.disk[1] = ScopedCacheHit(
        value: 'stale-1',
        fetchedAt: currentTime.subtract(const Duration(minutes: 20)),
      );
      harness.disk[2] = ScopedCacheHit(
        value: 'stale-2',
        fetchedAt: currentTime.subtract(const Duration(minutes: 20)),
      );
      harness.onFetch = (id) async {
        if (id.userId == 1) throw const FormatException('服务维护');
        return 'ok-2';
      };

      final c = makeContainer();
      addTearDown(c.dispose);
      final sub = c.listen(testProvider, (_, _) {});
      addTearDown(sub.close);

      expect(await c.read(testProvider.future), 'stale-1');
      await Future<void>.delayed(Duration.zero);
      expect(harness.fetchCalls, 1);

      // Invalidate & rebuild user 1 within 5m backoff -> must skip auto-revalidation.
      currentTime = currentTime.add(const Duration(minutes: 2));
      c.invalidate(testProvider);
      expect(await c.read(testProvider.future), 'stale-1');
      await Future<void>.delayed(Duration.zero);
      expect(harness.fetchCalls, 1);
      expect(
        c.read(cacheTelemetryProvider).statsFor(CacheDomain.logistics).backoffSkips,
        1,
      );

      // Switch to user 2 -> not in backoff, revalidates normally.
      c.read(identityProvider.notifier).state = (ownerId: 1, userId: 2, assistId: 2);
      expect(await c.read(testProvider.future), 'stale-2');
      await Future<void>.delayed(Duration.zero);
      expect(harness.fetchCalls, 2);
      expect(c.read(testProvider).requireValue, 'ok-2');
    });

    test('ensureFresh() respects adaptive TTL, triggers stale fetch, and honors backoff', () async {
      harness.disk[1] = ScopedCacheHit(value: 'v1', fetchedAt: currentTime);
      harness.onFetch = (_) async => 'v2';

      final c = makeContainer();
      addTearDown(c.dispose);
      final sub = c.listen(testProvider, (_, _) {});
      addTearDown(sub.close);
      await c.read(testProvider.future);

      final notifier = c.read(testProvider.notifier);
      // Within 10m TTL -> 0 network.
      currentTime = currentTime.add(const Duration(minutes: 5));
      await notifier.ensureFresh();
      expect(harness.fetchCalls, 0);

      // Past 10m TTL -> triggers 1 background fetch.
      currentTime = currentTime.add(const Duration(minutes: 6));
      await notifier.ensureFresh();
      expect(harness.fetchCalls, 1);
      expect(c.read(testProvider).requireValue, 'v2');

      // Next stale check fails -> enters 5m backoff, subsequent ensureFresh skips.
      harness.onFetch = (_) async => throw const FormatException('timeout');
      currentTime = currentTime.add(const Duration(minutes: 11));
      await notifier.ensureFresh();
      expect(harness.fetchCalls, 2);
      currentTime = currentTime.add(const Duration(minutes: 2));
      await notifier.ensureFresh();
      expect(harness.fetchCalls, 2);
    });

    test('refresh() when unauthenticated is a safe no-op', () async {
      final c = makeContainer();
      addTearDown(c.dispose);
      c.read(identityProvider.notifier).state = (ownerId: 1, userId: null, assistId: null);
      final sub = c.listen(testProvider, (_, _) {});
      addTearDown(sub.close);

      await expectLater(c.read(testProvider.future), throwsA(isA<FormatException>()));
      await c.read(testProvider.notifier).refresh();
      expect(harness.fetchCalls, 0);
    });
  });

  group('FeatureSessionCache LRU & Singleflight', () {
    test('evicts least recently used entry and touches on get', () {
      var now = DateTime(2026, 11, 30, 10, 0);
      final cache = FeatureSessionCache(maxEntries: 2, now: () => now);
      cache.put('a', 1);
      cache.put('b', 2);
      // Touch 'a' so 'b' becomes LRU.
      expect(cache.get<int>('a')?.data, 1);
      cache.put('c', 3);

      expect(cache.get<int>('b'), isNull);
      expect(cache.get<int>('a')?.data, 1);
      expect(cache.get<int>('c')?.data, 3);
    });

    test('getOrFetch coalesces concurrent calls and respects TTL', () async {
      var now = DateTime(2026, 11, 30, 10, 0);
      final cache = FeatureSessionCache(now: () => now);
      var calls = 0;
      final gate = Completer<String>();

      final f1 = cache.getOrFetch(
        'buildings',
        ttl: const Duration(minutes: 5),
        fetch: () {
          calls++;
          return gate.future;
        },
      );
      final f2 = cache.getOrFetch(
        'buildings',
        ttl: const Duration(minutes: 5),
        fetch: () async {
          calls++;
          return 'unexpected';
        },
      );
      gate.complete('ok-1');
      expect(await Future.wait([f1, f2]), ['ok-1', 'ok-1']);
      expect(calls, 1);

      // Within TTL: returns cached without calling fetch.
      now = now.add(const Duration(minutes: 2));
      final hit = await cache.getOrFetch(
        'buildings',
        ttl: const Duration(minutes: 5),
        fetch: () async {
          calls++;
          return 'ok-2';
        },
      );
      expect(hit, 'ok-1');
      expect(calls, 1);

      // Past TTL: re-fetches.
      now = now.add(const Duration(minutes: 5));
      final refreshed = await cache.getOrFetch(
        'buildings',
        ttl: const Duration(minutes: 5),
        fetch: () async {
          calls++;
          return 'ok-2';
        },
      );
      expect(refreshed, 'ok-2');
      expect(calls, 2);
    });
  });
}
