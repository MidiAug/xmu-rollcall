import 'package:flutter_test/flutter_test.dart';
import 'package:xmu_rollcall/features/lifestyle/life_service_balance.dart';

void main() {
  group('校园卡余额', () {
    test('读「余额」标签后的金额', () {
      expect(parseCampusCardBalance('校园卡余额 ¥128.50'), 128.5);
      expect(parseCampusCardBalance('账户余额：12.3 元'), 12.3);
      expect(parseCampusCardBalance('余额\n0.00'), 0);
    });

    test('页面没有余额标签时不把充值金额当余额', () {
      expect(parseCampusCardBalance('本次充值 ¥50.00'), isNull);
      expect(parseCampusCardBalance('请选择充值金额'), isNull);
      expect(parseCampusCardBalance(''), isNull);
    });

    test('有余额标签但金额离得远时退回裸 ¥ 值', () {
      expect(parseCampusCardBalance('校园卡余额（元）\n¥8.80\n更新时间 01:20'), 8.8);
    });
  });

  group('电费读数', () {
    test('保留页面给出的单位', () {
      expect(parseElectricityReading('剩余电量 45.6 度'), '45.6 度');
      expect(parseElectricityReading('电费余额：12.30 元'), '12.30 元');
      expect(parseElectricityReading('剩余电量\n8 kWh'), '8 kWh');
    });

    test('没写单位时按电量度补充', () {
      expect(parseElectricityReading('电量余额 12.5'), '12.5 度');
    });

    test('没有电量信息时返回空', () {
      expect(parseElectricityReading('请选择房间'), isNull);
    });
  });

  group('页面快照', () {
    test('同一页文本同时出新余额与电费时各自打时间戳', () {
      final at = DateTime(2026, 11, 25, 1, 55);
      final snapshot = const LifeServiceSnapshot().merge(
        '校园卡余额 ¥20.00\n宿舍剩余电量 33.3 度',
        now: at,
      );
      expect(snapshot.cardBalance, 20);
      expect(snapshot.cardUpdatedAt, at);
      expect(snapshot.electricity, '33.3 度');
      expect(snapshot.powerUpdatedAt, at);
      expect(snapshot.attemptedAt, at);
      expect(snapshot.issue, LifeUpdateIssue.none);
    });

    test('页面没有新数值时保持原快照', () {
      const before = LifeServiceSnapshot(cardBalance: 5);
      expect(before.merge('请选择充值金额'), same(before));
    });

    test('只有电费更新时不清掉已有余额与它的时间戳', () {
      final earlier = DateTime(2026, 11, 24, 9);
      final later = DateTime(2026, 11, 25, 2);
      final before = LifeServiceSnapshot(
        cardBalance: 5,
        cardUpdatedAt: earlier,
      );
      final after = before.merge('剩余电量 10 度', now: later);
      expect(after.cardBalance, 5);
      expect(after.cardUpdatedAt, earlier);
      expect(after.powerUpdatedAt, later);
    });

    test('失败只改提示，不动数值和时间戳', () {
      final at = DateTime(2026, 11, 25, 1);
      final before = LifeServiceSnapshot(cardBalance: 5, cardUpdatedAt: at);
      final after = before.markAttempt(LifeUpdateIssue.unreachable);
      expect(after.cardBalance, 5);
      expect(after.cardUpdatedAt, at);
      expect(after.issue, LifeUpdateIssue.unreachable);
      expect(after.attemptedAt, isNotNull);
    });

    test('JSON 往返保留所有字段', () {
      final at = DateTime(2026, 11, 25, 1, 55);
      final before = LifeServiceSnapshot(
        cardBalance: 128.5,
        cardUpdatedAt: at,
        electricity: '45.6 度',
        powerUpdatedAt: at,
        issue: LifeUpdateIssue.failed,
        attemptedAt: at,
      );
      final after = LifeServiceSnapshot.fromJson(before.toJson());
      expect(after.cardBalance, 128.5);
      expect(after.cardUpdatedAt, at);
      expect(after.electricity, '45.6 度');
      expect(after.powerUpdatedAt, at);
      expect(after.issue, LifeUpdateIssue.failed);
      expect(after.attemptedAt, at);
    });
  });

  group('卡片提示文案', () {
    final now = DateTime(2026, 11, 25, 2, 0);

    test('没有数值时按原因给下一步', () {
      expect(
        lifeServiceHint(
          value: null,
          updatedAt: null,
          issue: LifeUpdateIssue.none,
          now: now,
        ),
        '登录后自动读取',
      );
      expect(
        lifeServiceHint(
          value: null,
          updatedAt: null,
          issue: LifeUpdateIssue.needsLogin,
          now: now,
        ),
        '登录小灵龙后自动读取',
      );
      expect(
        lifeServiceHint(
          value: null,
          updatedAt: null,
          issue: LifeUpdateIssue.unreachable,
          now: now,
        ),
        '需要校园网，未读取',
      );
      expect(
        lifeServiceHint(
          value: null,
          updatedAt: null,
          issue: LifeUpdateIssue.failed,
          now: now,
        ),
        '更新失败，未读取',
      );
    });

    test('当天的新鲜数值只给时间', () {
      expect(
        lifeServiceHint(
          value: 1,
          updatedAt: DateTime(2026, 11, 25, 1, 55),
          issue: LifeUpdateIssue.none,
          now: now,
        ),
        '更新于 01:55',
      );
    });

    test('超过 6 小时提示可能已过期', () {
      expect(
        lifeServiceHint(
          value: 1,
          updatedAt: DateTime(2026, 11, 24, 9, 5),
          issue: LifeUpdateIssue.none,
          now: now,
        ),
        '更新于 11-24 09:05，可能已过期',
      );
    });

    test('更新失败时保留数值但说清楚是上次数据', () {
      expect(
        lifeServiceHint(
          value: 1,
          updatedAt: DateTime(2026, 11, 25, 1, 55),
          issue: LifeUpdateIssue.unreachable,
          now: now,
        ),
        '更新失败，显示 01:55 的数据',
      );
    });
  });
}
