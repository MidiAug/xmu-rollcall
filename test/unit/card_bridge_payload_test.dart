import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:xmu_rollcall/features/campus_card/campus_card_entry.dart';
import 'package:xmu_rollcall/features/campus_card/card_pay_instruction.dart';

/// 小灵龙 1.4.7 的支付桥：H5 调 `AndroidFunc.SynObject(<DES base64>)`，
/// 原生 `utils.a.a()` 用 key=iv=`SYNJONES` 解出明文，明文以
/// `openapi.alipay.com/` 开头时把其后一段交给 `PayTask.payV2(orderString)`。
/// 夹具由 .NET 的 DES 实现独立生成，用来交叉验证 Dart 侧解码。
Map<String, dynamic> _fixtures() =>
    jsonDecode(
          File('test/fixtures/card_bridge_payload.json').readAsStringSync(),
        )
        as Map<String, dynamic>;

Map<String, String> _case(String name) {
  final value = _fixtures()[name] as Map<String, dynamic>;
  return {'plaintext': value['plaintext'] as String, 'payload': value['payload'] as String};
}

const imei32 = 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';

void main() {
  group('card bridge payload', () {
    test('decrypts the alipay instruction to the exact plaintext', () {
      final fixture = _case('alipay');
      expect(
        decryptCardBridgePayload(fixture['payload']!),
        fixture['plaintext'],
      );
    });

    test('keeps the orderString and drops the prefix marker', () {
      final instruction = parseCardPayInstruction(_case('alipay')['payload']!);
      expect(instruction, isNotNull);
      expect(instruction!.channel, CardPayChannel.alipay);
      final order = instruction.orderString!;
      expect(order.startsWith('app_id=2021000000000000&'), isTrue);
      expect(order.contains('method=alipay.trade.app.pay'), isTrue);
      expect(order.contains(cardAlipayPrefix), isFalse);
      expect(order.contains('gateway.do'), isFalse);
    });

    test('builds the same cashier URL payV2 would open', () {
      final instruction = parseCardPayInstruction(_case('alipay')['payload']!);
      final cashier = instruction!.alipayCashier!;
      expect(cashier.host, 'openapi.alipay.com');
      expect(cashier.path, '/gateway.do');
      expect(cashier.query, instruction.orderString);
      expect(cashier.toString(), startsWith('https://openapi.alipay.com/gateway.do?app_id='));
    });

    test('exposes an alipays scheme fallback', () {
      final instruction = parseCardPayInstruction(_case('alipay')['payload']!);
      final app = instruction!.alipayAppUri!;
      expect(app.scheme, 'alipays');
      expect(app.host, 'platformapi');
      expect(app.queryParameters['appId'], '20000067');
      // 支付宝从 url 参数里取回收银台地址；百分号编码在 Uri 解析时会被规范化，
      // 这里只校验语义：host/path/关键参数都在，且没有丢掉 orderString 的字段。
      final target = app.queryParameters['url']!;
      expect(target, contains('openapi.alipay.com/gateway.do'));
      expect(target, contains('app_id=2021000000000000'));
      expect(target, contains('method=alipay.trade.app.pay'));
      expect(target, contains('sign=Zml4dHVyZQ'));
    });

    test('accepts the full gateway URL form of the same instruction', () {
      final instruction = parseCardPayInstruction(
        _case('alipayUrlForm')['payload']!,
      );
      expect(instruction!.channel, CardPayChannel.alipay);
      expect(instruction.orderString, 'app_id=2021000000000000&method=alipay.trade.app.pay&sign=Zml4dHVyZQ');
      expect(instruction.alipayCashier, isNotNull);
    });

    test('classifies non-alipay channels without inventing a cashier URL', () {
      final instruction = parseCardPayInstruction(_case('wechat')['payload']!);
      expect(instruction!.channel, CardPayChannel.wechat);
      expect(instruction.command, 'SPayWeChat');
      expect(instruction.alipayCashier, isNull);
    });

    test('rejects payloads that are not DES blocks', () {
      expect(decryptCardBridgePayload('not-base64!!'), isNull);
      expect(parseCardPayInstruction('AAA='), isNull);
      expect(parseCardPayInstruction(''), isNull);
    });
  });

  group('campus card entry url', () {
    test('login url carries the same public parameters the app sends', () {
      final uri = campusCardLoginUri(
        token: 'T0KEN',
        imei: imei32,
        now: DateTime(2026, 11, 25, 1, 35, 0),
      );
      expect(uri.host, 'ecardpay.xmu.edu.cn');
      expect(uri.path, '/Phone/Login');
      final q = uri.queryParameters;
      expect(q['sourcetype'], 'T0KEN');
      expect(q['imei'], imei32);
      expect(q['time'], '20261125013500');
      expect(q['versionName'], '1.4.7');
      expect(q['versionCode'], '10407');
      expect(q['clientType'], '1');
      expect(q.containsKey('md5string'), isFalse);
    });

    test('anonymous login falls back to sourcetype=0', () {
      final uri = campusCardLoginUri(now: DateTime(2026, 11, 25));
      expect(uri.queryParameters['sourcetype'], '0');
    });

    test('service url points at the H5 hall', () {
      final uri = campusCardServiceUri(token: 'T');
      expect(uri.path, '/PPage/service');
      expect(uri.queryParameters['sourcetype'], 'T');
    });

    test('bridge page paths resolve against the school H5 origin', () {
      expect(
        campusCardResolvePage('PPage/Account').toString(),
        'https://ecardpay.xmu.edu.cn/PPage/Account',
      );
      expect(
        campusCardResolvePage('https://example.com/x').toString(),
        'https://example.com/x',
      );
    });
  });
}


