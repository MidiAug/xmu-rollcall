import 'dart:convert';
import 'dart:typed_data';

import 'package:pointycastle/export.dart';

/// 小灵龙 H5 通过 `AndroidFunc.SynObject` 下发的支付指令是
/// DES/CBC/PKCS5Padding + Base64，key 与 IV 都是 `SYNJONES`
/// （`synjones.commerce.utils.a.a(String)`，见 tasks/2026-11-24-xiaolinglong-re/01-analysis.md §5.3）。
const cardBridgeSecret = 'SYNJONES';

/// 原生只在明文里找这个前缀，取其后一段当支付宝 `orderString`
/// （`JSOpenPageInterface.SynObject` → `openAliPayInitatehoe` →
/// `BaseWebActivity.onEvent(JSOpenPageInterface.b)` → `PayTask.payV2`）。
const cardAlipayPrefix = 'openapi.alipay.com';

enum CardPayChannel { alipay, wechat, unionpay, other, unknown }

/// 一条已经解出明文的桥指令。
class CardPayInstruction {
  const CardPayInstruction({
    required this.channel,
    required this.plaintext,
    this.orderString,
    this.command,
  });

  final CardPayChannel channel;
  final String plaintext;

  /// 仅支付宝通道：`alipay.trade.app.pay` 的 orderString。
  final String? orderString;

  /// 其他通道的指令名，如 `SPayWeChat`、`unionpayapp`。
  final String? command;

  /// 等价于原生 `PayTask.payV2(orderString)` 的收银台地址。
  Uri? get alipayCashier {
    final order = orderString;
    if (channel != CardPayChannel.alipay || order == null || order.isEmpty) {
      return null;
    }
    return Uri.parse('https://$cardAlipayPrefix/gateway.do?$order');
  }

  /// 支付宝 App 的 scheme 唤起；收银台地址被浏览器拦截时兜底。
  Uri? get alipayAppUri {
    final cashier = alipayCashier;
    if (cashier == null) return null;
    final encoded = Uri.encodeComponent(cashier.toString());
    return Uri.parse(
      'alipays://platformapi/startapp?appId=20000067&url=$encoded',
    );
  }
}

/// 解出桥指令明文；不是合法 DES 负载时返回 null。
///
/// pointycastle 3.9 只保留 `DESedeEngine`，但 EDE 在 K1=K2=K3 时与单 DES 等价，
/// 因此把 8 字节密钥重复三次即可复现原生 `Cipher.getInstance("DES/CBC/PKCS5Padding")`；
/// `test/fixtures/card_bridge_payload.json` 的夹具由 .NET 的 DES 实现交叉验证。
String? decryptCardBridgePayload(String payload) {
  final trimmed = payload.trim();
  if (trimmed.isEmpty) return null;
  try {
    final input = base64.decode(trimmed);
    if (input.isEmpty || input.length % 8 != 0) return null;
    final secret = Uint8List.fromList(utf8.encode(cardBridgeSecret));
    final key = Uint8List.fromList([...secret, ...secret, ...secret]);
    final cipher = CBCBlockCipher(DESedeEngine())
      ..init(false, ParametersWithIV(KeyParameter(key), secret));
    final out = Uint8List(input.length);
    var offset = 0;
    while (offset < out.length) {
      offset += cipher.processBlock(input, offset, out, offset);
    }
    final pad = out.last;
    final end = pad >= 1 && pad <= 8 ? out.length - pad : out.length;
    return utf8.decode(out.sublist(0, end), allowMalformed: true);
  } catch (_) {
    return null;
  }
}

/// 把明文归类成支付通道。前缀判定与原生一致：只要含 `openapi.alipay.com`
/// 就走支付宝，其余按 `指令&参数` 的首段匹配。
CardPayInstruction? parseCardPayInstruction(String payload) {
  final plaintext = decryptCardBridgePayload(payload);
  if (plaintext == null) return null;
  return instructionFromPlaintext(plaintext);
}

CardPayInstruction instructionFromPlaintext(String plaintext) {
  final trimmed = plaintext.trim();
  final prefixAt = trimmed.toLowerCase().indexOf(cardAlipayPrefix);
  if (prefixAt >= 0) {
    var tail = trimmed.substring(prefixAt + cardAlipayPrefix.length);
    if (tail.startsWith('/')) tail = tail.substring(1);
    if (tail.startsWith('gateway.do?')) {
      tail = tail.substring('gateway.do?'.length);
    }
    return CardPayInstruction(
      channel: CardPayChannel.alipay,
      plaintext: plaintext,
      orderString: tail,
    );
  }

  final command = trimmed.split('&').first;
  final channel = switch (command) {
    'SPayWeChat' || 'OpenABCWeChat' => CardPayChannel.wechat,
    'unionpayapp' => CardPayChannel.unionpay,
    'OpenCBCPay' || 'AwakenICBCPaySDK' || 'OpenABCPay' => CardPayChannel.other,
    'OpenOtherApp' => CardPayChannel.other,
    _ => CardPayChannel.unknown,
  };
  return CardPayInstruction(
    channel: channel,
    plaintext: plaintext,
    command: command,
  );
}
