import 'dart:async';
import 'dart:convert';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xmu_rollcall/core/cache/cache_policy.dart';
import 'package:xmu_rollcall/core/cache/cache_registry.dart';
import 'package:xmu_rollcall/core/cache/scoped_swr_notifier.dart';
import 'package:xmu_rollcall/features/academic/academic_access.dart';
import 'package:xmu_rollcall/features/browser/browser_session.dart';
import 'logistics_client.dart';
import 'logistics_models.dart';
export 'logistics_models.dart';

String logisticsCacheKey(BrowserIdentity identity) =>
    'logistics_v1_${identity.ownerId}_${identity.userId}';
String logisticsLastLocationKey(BrowserIdentity identity) =>
    '${logisticsCacheKey(identity)}_last_location';

final logisticsClientFactoryProvider = Provider<LogisticsClient Function()>(
  (ref) => LogisticsClient.new,
);

final logisticsProvider =
    AsyncNotifierProvider.autoDispose<LogisticsNotifier, LogisticsSnapshot>(
      LogisticsNotifier.new,
    );

class LogisticsNotifier extends ScopedSwrNotifier<LogisticsSnapshot> {
  LogisticsClient? _client;
  Future<void>? _moreFlight;

  @override
  CacheDomain get domain => CacheDomain.logistics;

  @override
  String formatError(Object error) =>
      error is FormatException ? error.message : '后勤更新失败，请稍后重试';

  @override
  void onIdentityReset(BrowserIdentity next) {
    _client?.dio.close(force: true);
    _client = null;
    _moreFlight = null;
  }

  @override
  void onDisposeResources() {
    _client?.dio.close(force: true);
    _client = null;
  }

  @override
  Future<ScopedCacheHit<LogisticsSnapshot>?> readCache(
    BrowserIdentity identity,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(logisticsCacheKey(identity));
    if (raw == null) return null;
    try {
      final snapshot = LogisticsSnapshot.fromJson(
        jsonDecode(raw) as Map<String, dynamic>,
      );
      return ScopedCacheHit(value: snapshot, fetchedAt: snapshot.fetchedAt);
    } catch (_) {
      /* Re-read an invalid cache without replacing it on failure. */
      return null;
    }
  }

  @override
  Duration freshFor(LogisticsSnapshot value, DateTime now) =>
      CachePolicy.logisticsFreshFor(
        hasActiveRepairs: value.repairs.any((r) => !r.completed),
      );

  @override
  String? computeContentHash(LogisticsSnapshot value) =>
      '${value.total}:${value.repairs.length}:${value.repairs.firstOrNull?.id}:${value.messages.length}:${value.messages.firstOrNull?.id}';

  @override
  Future<LogisticsSnapshot> fetchRemote(
    int revision,
    BrowserIdentity identity,
  ) => _fetch(revision);

  @override
  Future<void> writeCache(
    int revision,
    BrowserIdentity identity,
    LogisticsSnapshot value,
    DateTime fetchedAt,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    if (!isCurrent(revision)) throw StateError('账号已切换');
    if (!await prefs.setString(
      logisticsCacheKey(identity),
      jsonEncode(value.toJson()),
    )) {
      throw const FormatException('后勤数据未能保存，请稍后重试');
    }
  }

  Future<LogisticsSnapshot> _fetch(
    int revision, {
    LogisticsSnapshot? previous,
  }) async {
    final client = await _connected(revision);
    final page = previous == null ? 1 : previous.page + 1;
    final list = await client.repairs(page);
    final messages = previous == null ? await client.messages() : null;
    final rows = (list['rows'] as List)
        .map((e) => LogisticsRepair(e as Map<String, dynamic>))
        .toList();
    if (rows.isEmpty &&
        page > 1 &&
        (list['total'] as num) > previous!.repairs.length) {
      throw const FormatException('后勤分页结果不完整，请重新更新');
    }
    final result = LogisticsSnapshot(
      repairs: [...?previous?.repairs, ...rows],
      messages: messages == null
          ? previous!.messages
          : (messages['rows'] as List)
                .map((e) => LogisticsMessage(e as Map<String, dynamic>))
                .toList(),
      total: (list['total'] as num).toInt(),
      page: page,
      fetchedAt: previous?.fetchedAt ?? now(),
    );
    if (!isCurrent(revision) || !await client.identityGuard!()) {
      throw StateError('账号已切换');
    }
    return result;
  }

  Future<LogisticsClient> _connected(int revision) async {
    final access = await ref.read(academicIdentityResolverProvider)(
      identity.userId!,
    );
    if (!isCurrent(revision)) throw StateError('账号已切换');
    if (access == null || access.username == null) {
      throw const FormatException('请重新登录所选账号以连接后勤');
    }
    final client = _client ??= ref.read(logisticsClientFactoryProvider)();
    client.identityGuard = () async =>
        isCurrent(revision) && await access.isCurrent();
    await client.connect(
      username: access.username!,
      password: access.password,
      sso: access.sso,
    );
    return client;
  }

  Future<T> run<T>(Future<T> Function(LogisticsClient client) action) async {
    final revision = currentRevision;
    final client = await _connected(revision);
    final result = await action(client);
    if (!isCurrent(revision) || !await client.identityGuard!()) {
      throw StateError('账号已切换');
    }
    return result;
  }

  Future<void> afterMutation() => refresh(afterMutation: true);

  Future<LogisticsRepairLocation?> lastRepairLocation() async {
    final revision = currentRevision;
    final prefs = await SharedPreferences.getInstance();
    if (!isCurrent(revision)) throw StateError('账号已切换');
    final raw = prefs.getString(logisticsLastLocationKey(identity));
    if (raw != null) {
      try {
        return LogisticsRepairLocation.fromJson(
          jsonDecode(raw) as Map<String, dynamic>,
        );
      } catch (_) {
        // Use the already loaded personal history when this local shortcut is invalid.
      }
    }
    final previous = state.valueOrNull?.repairs.firstOrNull;
    if (previous == null ||
        previous.areaId.isEmpty ||
        previous.area.isEmpty ||
        previous.address.isEmpty) {
      return null;
    }
    return LogisticsRepairLocation(
      areaId: previous.areaId,
      areaName: previous.area,
      address: previous.address,
    );
  }

  Future<String> submitRepair(Map<String, dynamic> form) async {
    final revision = currentRevision;
    final currentIdentity = identity;
    final location = LogisticsRepairLocation.fromJson(form);
    final id = await run((client) => client.submitRepair(form));
    // A local preference failure must never turn a confirmed server submission
    // into a failed form that invites the user to submit the same repair again.
    try {
      final prefs = await SharedPreferences.getInstance();
      if (isCurrent(revision)) {
        await prefs.setString(
          logisticsLastLocationKey(currentIdentity),
          jsonEncode(location.toJson()),
        );
      }
    } catch (_) {
      // The repair succeeded; only the optional reuse shortcut was not saved.
    }
    return id;
  }

  @override
  Future<void> refresh({
    bool more = false,
    bool automatic = false,
    bool afterMutation = false,
  }) {
    if (!more) {
      return super.refresh(automatic: automatic, afterMutation: afterMutation);
    }
    if (_moreFlight != null) return _moreFlight!;
    final revision = currentRevision;
    return _moreFlight = _loadMore(revision).whenComplete(() {
      if (isCurrent(revision)) _moreFlight = null;
    });
  }

  Future<void> _loadMore(int revision) async {
    final old = state.valueOrNull;
    if (old == null || old.repairs.length >= old.total) return;
    updating = true;
    warning = null;
    state = const AsyncLoading<LogisticsSnapshot>().copyWithPrevious(state);
    try {
      final next = await _fetch(revision, previous: old);
      if (isCurrent(revision)) {
        updating = false;
        await publishUpdatedSnapshot(revision, next, next.fetchedAt);
      }
    } catch (error) {
      if (!isCurrent(revision)) return;
      updating = false;
      warning = formatError(error);
      state = AsyncData(old);
    }
  }
}
