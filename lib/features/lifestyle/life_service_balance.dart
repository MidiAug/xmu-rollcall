/// 生活服务卡片上的余额来自「已登录的小灵龙 H5 页面可见文本」。
///
/// 学校 H5 的账户/电费接口字段尚未抓到（校外 400/403，见
/// tasks/2026-11-24-xiaolinglong-re/07-alipay-jump.md），所以这里不猜字段、
/// 也不调接口，只从页面文字里取一个可核对的数；取不到就明确说读不到，
/// 不用 0 或缓存冒充当前值。
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:xmu_rollcall/features/auth/auth_controller.dart';
import 'package:xmu_rollcall/features/rollcall/rollcall_account.dart';

import 'life_service_cache.dart';

final _cardBalanceRe = RegExp(
  r'余额[^0-9¥￥]{0,8}[¥￥]?\s*([0-9]{1,6}(?:\.[0-9]{1,2})?)',
);
final _cardAmountRe = RegExp(r'[¥￥]\s*([0-9]{1,6}(?:\.[0-9]{1,2})?)');
final _electricityRe = RegExp(
  r'((?:剩余电量|电量余额|电费余额|剩余金额)[^0-9]{0,8}([0-9]{1,6}(?:\.[0-9]{1,2})?)\s*(度|kWh|kwh|元)?)',
);
final _electricityLooseRe = RegExp(r'([0-9]{1,6}(?:\.[0-9]{1,2})?)\s*(度|kWh|kwh)');

/// 超过这个时长就提示「可能已过期」，不把旧值当当前值。
const lifeServiceFreshness = Duration(hours: 6);

/// 校园卡可用余额（元）。只有页面出现「余额」时才接受裸 `¥xx` 兜底，
/// 避免把「充值 ¥50」这类金额当成余额。
double? parseCampusCardBalance(String text) {
  final byLabel = _cardBalanceRe.firstMatch(text);
  final fallback = text.contains('余额') ? _cardAmountRe.firstMatch(text) : null;
  final raw = byLabel?.group(1) ?? fallback?.group(1);
  if (raw == null) return null;
  return double.tryParse(raw);
}

/// 电费的原始读数，例如 `45.6 度`、`12.30 元`；单位由页面决定，这里不换算。
String? parseElectricityReading(String text) {
  final labelled = _electricityRe.firstMatch(text);
  if (labelled != null) {
    final value = labelled.group(2);
    final unit = labelled.group(3);
    return unit == null ? '$value 度' : '$value $unit';
  }
  final loose = _electricityLooseRe.firstMatch(text);
  if (loose != null) return '${loose.group(1)} ${loose.group(2)}';
  return null;
}

/// 最近一次尝试的结果。卡片用它决定提示文案，不用它覆盖已有数值。
enum LifeUpdateIssue { none, needsLogin, unreachable, failed }

class LifeServiceSnapshot {
  const LifeServiceSnapshot({
    this.cardBalance,
    this.cardUpdatedAt,
    this.electricity,
    this.powerUpdatedAt,
    this.issue = LifeUpdateIssue.none,
    this.attemptedAt,
    this.cardAccount,
    bool cardLost = false,
    bool cardFrozen = false,
    this.cardExpiry,
  })
      // ignore: prefer_initializing_formals
      : _cardLost = cardLost,
        // ignore: prefer_initializing_formals
        _cardFrozen = cardFrozen;

  final double? cardBalance;
  final DateTime? cardUpdatedAt;
  final String? electricity;
  final DateTime? powerUpdatedAt;
  final LifeUpdateIssue issue;
  final DateTime? attemptedAt;

  /// 校园卡卡号（来自 ecardpay 的 GetCardInfo）。
  final String? cardAccount;

  // 存成可空、对外暴露非空 getter：热重载时旧实例没有这些字段会读到 null，
  // 直接声明 `bool` 会抛 "type 'Null' is not a subtype of type 'bool'"。
  final bool? _cardLost;
  final bool? _cardFrozen;

  /// 挂失 / 冻结状态，直接来自接口的 `lostflag` / `freezeflag`。
  bool get cardLost => _cardLost ?? false;
  bool get cardFrozen => _cardFrozen ?? false;

  /// 有效期，接口给的是 `yyyyMMdd`。
  final String? cardExpiry;

  bool get hasAny => cardBalance != null || electricity != null;

  LifeServiceSnapshot merge(String pageText, {DateTime? now}) {
    final at = now ?? DateTime.now();
    final card = parseCampusCardBalance(pageText);
    final power = parseElectricityReading(pageText);
    if (card == null && power == null) return this;
    return LifeServiceSnapshot(
      cardBalance: card ?? cardBalance,
      cardUpdatedAt: card == null ? cardUpdatedAt : at,
      electricity: power ?? electricity,
      powerUpdatedAt: power == null ? powerUpdatedAt : at,
      issue: LifeUpdateIssue.none,
      attemptedAt: at,
      cardAccount: cardAccount,
      cardLost: cardLost,
      cardFrozen: cardFrozen,
      cardExpiry: cardExpiry,
    );
  }

  /// 用 `/User/GetCardInfo` 的实抓数据覆盖余额与电费账户。
  LifeServiceSnapshot applyCardInfo(
    double balanceYuan,
    double electricityYuan, {
    String? account,
    bool lost = false,
    bool frozen = false,
    String? expiry,
    DateTime? now,
  }) {
    final at = now ?? DateTime.now();
    return LifeServiceSnapshot(
      cardBalance: balanceYuan,
      cardUpdatedAt: at,
      electricity: '${electricityYuan.toStringAsFixed(2)} 元',
      powerUpdatedAt: at,
      issue: LifeUpdateIssue.none,
      attemptedAt: at,
      cardAccount: account ?? cardAccount,
      cardLost: lost,
      cardFrozen: frozen,
      cardExpiry: expiry ?? cardExpiry,
    );
  }

  /// 记一次失败的尝试：数值与读取时间不动，只改提示。
  LifeServiceSnapshot markAttempt(LifeUpdateIssue value, {DateTime? now}) =>
      LifeServiceSnapshot(
        cardBalance: cardBalance,
        cardUpdatedAt: cardUpdatedAt,
        electricity: electricity,
        powerUpdatedAt: powerUpdatedAt,
        issue: value,
        attemptedAt: now ?? DateTime.now(),
        cardAccount: cardAccount,
        cardLost: cardLost,
        cardFrozen: cardFrozen,
        cardExpiry: cardExpiry,
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
    'cardBalance': cardBalance,
    'cardUpdatedAt': cardUpdatedAt?.toIso8601String(),
    'electricity': electricity,
    'powerUpdatedAt': powerUpdatedAt?.toIso8601String(),
    'issue': issue.name,
    'attemptedAt': attemptedAt?.toIso8601String(),
    'cardAccount': cardAccount,
    'cardLost': cardLost,
    'cardFrozen': cardFrozen,
    'cardExpiry': cardExpiry,
  };

  static LifeServiceSnapshot fromJson(Map<String, dynamic> json) {
    double? money(Object? value) =>
        value is num ? value.toDouble() : double.tryParse('${value ?? ''}');
    DateTime? time(Object? value) =>
        value is String ? DateTime.tryParse(value) : null;
    final issue = LifeUpdateIssue.values.firstWhere(
      (value) => value.name == json['issue'],
      orElse: () => LifeUpdateIssue.none,
    );
    return LifeServiceSnapshot(
      cardBalance: money(json['cardBalance']),
      cardUpdatedAt: time(json['cardUpdatedAt']),
      electricity: json['electricity'] as String?,
      powerUpdatedAt: time(json['powerUpdatedAt']),
      issue: issue,
      attemptedAt: time(json['attemptedAt']),
      cardAccount: json['cardAccount'] as String?,
      cardLost: json['cardLost'] == true,
      cardFrozen: json['cardFrozen'] == true,
      cardExpiry: json['cardExpiry'] as String?,
    );
  }
}

/// 卡片副标题。有值时给更新时间；过期或失败仍然保留数值，但要把话说清楚。
String lifeServiceHint({
  required Object? value,
  required DateTime? updatedAt,
  required LifeUpdateIssue issue,
  DateTime? now,
}) {
  final clock = now ?? DateTime.now();
  final stamp = updatedAt == null ? null : _stamp(updatedAt, clock);
  if (value == null) {
    return switch (issue) {
      LifeUpdateIssue.unreachable => '需要校园网，未读取',
      LifeUpdateIssue.needsLogin => '登录小灵龙后自动读取',
      LifeUpdateIssue.failed => '更新失败，未读取',
      LifeUpdateIssue.none => '登录后自动读取',
    };
  }
  if (issue == LifeUpdateIssue.unreachable || issue == LifeUpdateIssue.failed) {
    return stamp == null ? '更新失败，显示上次数据' : '更新失败，显示 $stamp 的数据';
  }
  if (stamp == null) return '更新时间未知';
  final stale =
      updatedAt == null || clock.difference(updatedAt) > lifeServiceFreshness;
  return stale ? '更新于 $stamp，可能已过期' : '更新于 $stamp';
}

String _stamp(DateTime value, DateTime now) {
  String two(int v) => v.toString().padLeft(2, '0');
  final clock = '${two(value.hour)}:${two(value.minute)}';
  final sameDay =
      value.year == now.year && value.month == now.month && value.day == now.day;
  return sameDay ? clock : '${two(value.month)}-${two(value.day)} $clock';
}

/// 当前账号标识；生活服务的数值按账号隔离落到磁盘。
final lifeServiceUidProvider = Provider<int?>((ref) {
  final auth = ref.watch(authControllerProvider);
  if (!auth.isSignedIn) return null;
  final scope = ref.watch(selectedRollcallAccountProvider);
  return scope ?? auth.profile?.id;
});

final lifeServiceSnapshotProvider =
    StateNotifierProvider<LifeServiceSnapshotController, LifeServiceSnapshot>((
      ref,
    ) {
      final uid = ref.watch(lifeServiceUidProvider);
      return LifeServiceSnapshotController(uid: uid);
    });

class LifeServiceSnapshotController extends StateNotifier<LifeServiceSnapshot> {
  LifeServiceSnapshotController({required this.uid})
    : super(const LifeServiceSnapshot()) {
    unawaited(_restore());
  }

  final int? uid;

  Future<void> _restore() async {
    final id = uid;
    if (id == null) return;
    final cached = await readLifeServiceCache(id);
    if (!mounted || cached == null) return;
    // 读盘只补空状态，不覆盖页面已经读到的新值。
    if (state.cardBalance == null && state.electricity == null) {
      state = cached;
    }
  }

  /// 小灵龙 H5 每加载完一页就喂一次可见文本；没有新数值时保持原值。
  void absorbPage(String pageText, {DateTime? now}) {
    final next = state.merge(pageText, now: now);
    if (identical(next, state)) return;
    state = next;
    _persist();
  }

  /// 打开卡片页、请求失败等位置记录一次尝试结果，不覆盖已有数值。
  void markAttempt(LifeUpdateIssue issue, {DateTime? now}) {
    state = state.markAttempt(issue, now: now);
    _persist();
  }

  /// 用 `/User/GetCardInfo` 的返回值刷新（接口优先于页面文本）。
  void applyCardInfo(
    double balanceYuan,
    double electricityYuan, {
    String? account,
    bool lost = false,
    bool frozen = false,
    String? expiry,
    DateTime? now,
  }) {
    state = state.applyCardInfo(
      balanceYuan,
      electricityYuan,
      account: account,
      lost: lost,
      frozen: frozen,
      expiry: expiry,
      now: now,
    );
    _persist();
  }

  void _persist() {
    final id = uid;
    if (id == null) return;
    unawaited(writeLifeServiceCache(id, state));
  }
}



