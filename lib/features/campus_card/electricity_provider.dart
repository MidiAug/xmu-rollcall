import 'dart:async';
import 'dart:convert';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xmu_rollcall/core/cache/cache_policy.dart';
import 'package:xmu_rollcall/core/cache/cache_registry.dart';
import 'package:xmu_rollcall/core/cache/scoped_swr_notifier.dart';
import 'package:xmu_rollcall/core/logging/app_log.dart';
import 'package:xmu_rollcall/features/browser/browser_session.dart';
import 'campus_card_providers.dart';
import 'electricity_client.dart';
export 'electricity_client.dart';

String electricityCacheKey(BrowserIdentity v) =>
    'campus_electricity_v1_${v.ownerId}_${v.userId}';

final electricityClientFactoryProvider = Provider<ElectricityClient Function()>(
  (ref) => ElectricityClient.new,
);

final cachedElectricityProvider =
    FutureProvider.autoDispose<Map<CardElectricRoomKind, ElectricReading>>((
      ref,
    ) async {
      final identity = ref.watch(browserIdentityProvider);
      final p = await SharedPreferences.getInstance();
      try {
        final raw = p.getString(electricityCacheKey(identity));
        if (raw == null) return {};
        final data = cardMap(raw);
        return {
          for (final kind in CardElectricRoomKind.values)
            if (data[kind.name] != null)
              kind: ElectricReading.fromJson(cardMap(data[kind.name])),
        };
      } on FormatException {
        return {};
      }
    });

final electricityProvider =
    AsyncNotifierProvider.autoDispose<
      ElectricityNotifier,
      Map<CardElectricRoomKind, ElectricReading>
    >(ElectricityNotifier.new);

class ElectricityNotifier
    extends ScopedSwrNotifier<Map<CardElectricRoomKind, ElectricReading>> {
  @override
  CacheDomain get domain => CacheDomain.electricity;

  @override
  bool get returnValueWhenUnauthenticated => true;

  @override
  Map<CardElectricRoomKind, ElectricReading> unauthenticatedValue() => {};

  @override
  bool get emitThrottleWarning => false;

  @override
  String formatError(Object error) =>
      error is FormatException ? error.message : '电费查询未完成，请稍后重试';

  @override
  void watchExtraDependencies() {
    ref.watch(campusCardRoomRevisionProvider);
  }

  @override
  Future<ScopedCacheHit<Map<CardElectricRoomKind, ElectricReading>>?> readCache(
    BrowserIdentity identity,
  ) async {
    final revision = currentRevision;
    final cached = await ref.read(cachedElectricityProvider.future);
    if (!isCurrent(revision)) throw StateError('账号已切换');
    final rooms = await ref
        .read(campusCardInfoProvider.notifier)
        .savedElectricRooms();
    if (!isCurrent(revision)) throw StateError('账号已切换');
    AppLog.event(
      'electricity.restore',
      fields: {'roomCount': rooms.length, 'cachedCount': cached.length},
    );
    if (rooms.isEmpty) {
      return null;
    }
    final valid = <CardElectricRoomKind, ElectricReading>{};
    for (final entry in cached.entries) {
      final room = rooms[entry.key];
      if (room != null &&
          room.id == entry.value.room.id &&
          room.building.id == entry.value.room.building.id &&
          room.area.id == entry.value.room.area.id) {
        valid[entry.key] = entry.value;
      }
    }
    if (valid.isEmpty) return null;
    final oldest = valid.values
        .map((v) => v.checkedAt)
        .reduce((a, b) => a.isBefore(b) ? a : b);
    return ScopedCacheHit(
      value: valid,
      fetchedAt: oldest,
      forceRevalidate: valid.length != rooms.length,
    );
  }

  @override
  Future<Map<CardElectricRoomKind, ElectricReading>?> prepareBeforeColdFetch(
    int revision,
    BrowserIdentity identity,
  ) async {
    final rooms = await ref
        .read(campusCardInfoProvider.notifier)
        .savedElectricRooms();
    if (!isCurrent(revision)) throw StateError('账号已切换');
    if (rooms.isEmpty) {
      warning = '请先选择个人宿舍以查询电费';
      return {};
    }
    return null;
  }

  @override
  Duration freshFor(
    Map<CardElectricRoomKind, ElectricReading> value,
    DateTime now,
  ) {
    if (value.isEmpty) return const Duration(minutes: 5);
    final minBalance = value.values
        .map((v) => v.balance)
        .reduce((a, b) => a < b ? a : b);
    final minKwh = value.values
        .map((v) => v.kwh)
        .reduce((a, b) => a < b ? a : b);
    return CachePolicy.electricityFreshFor(
      minBalance: minBalance,
      minKwh: minKwh,
      lastMutationAt: lastMutationAt,
      now: now,
    );
  }

  @override
  String? computeContentHash(Map<CardElectricRoomKind, ElectricReading> value) {
    if (value.isEmpty) return '';
    final entries = value.entries.toList()
      ..sort((a, b) => a.key.name.compareTo(b.key.name));
    return entries
        .map((e) => '${e.key.name}:${e.value.room.id}:${e.value.balance}:${e.value.kwh}')
        .join('|');
  }

  @override
  Future<Map<CardElectricRoomKind, ElectricReading>> fetchRemote(
    int revision,
    BrowserIdentity identity,
  ) async {
    final rooms = await ref
        .read(campusCardInfoProvider.notifier)
        .savedElectricRooms();
    if (!isCurrent(revision)) throw StateError('账号已切换');
    if (rooms.isEmpty) {
      warning = '请先选择个人宿舍以查询电费';
      AppLog.event('electricity.rooms.missing');
      return {};
    }
    final c = ref.read(electricityClientFactoryProvider)();
    c.identityGuard = () async => isCurrent(revision);
    final result = <CardElectricRoomKind, ElectricReading>{};
    try {
      for (final entry in rooms.entries) {
        result[entry.key] = await c.read(entry.value);
      }
      if (!isCurrent(revision)) throw StateError('账号已切换');
      AppLog.event(
        'electricity.query.success',
        fields: {'readingCount': result.length},
      );
      return result;
    } catch (e) {
      AppLog.event(
        'electricity.query.failed',
        level: 'W',
        fields: {
          'errorType': e.runtimeType.toString(),
          'roomCount': rooms.length,
        },
      );
      rethrow;
    } finally {
      c.close();
    }
  }

  @override
  Future<void> writeCache(
    int revision,
    BrowserIdentity identity,
    Map<CardElectricRoomKind, ElectricReading> value,
    DateTime fetchedAt,
  ) async {
    if (value.isEmpty) return;
    final p = await SharedPreferences.getInstance();
    if (!isCurrent(revision)) throw StateError('账号已切换');
    await p.setString(
      electricityCacheKey(identity),
      jsonEncode({
        for (final e in value.entries) e.key.name: e.value.toJson(),
      }),
    );
  }

  @override
  void onCacheWritten(
    BrowserIdentity identity,
    Map<CardElectricRoomKind, ElectricReading> value,
    DateTime fetchedAt,
  ) {
    if (value.isEmpty) {
      warning = '请先选择个人宿舍以查询电费';
      return;
    }
    ref.invalidate(cachedElectricityProvider);
  }
}
