import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import 'card_pay_instruction.dart';

enum CardPayLaunchResult { cashier, app, unsupported, failed }

typedef CardPayLauncher =
    Future<CardPayLaunchResult> Function(String bridgePayload);

/// 只负责把桥指令变成一次外部跳转，不构造交易：金额、订单号、签名都在
/// H5 与学校/支付宝服务端之间完成。
final cardPayLauncherProvider = Provider<CardPayLauncher>(
  (ref) => launchCardPayFromBridge,
);

Future<CardPayLaunchResult> launchCardPayFromBridge(String payload) async {
  final instruction = parseCardPayInstruction(payload);
  if (instruction == null) return CardPayLaunchResult.failed;
  switch (instruction.channel) {
    case CardPayChannel.alipay:
      return launchAlipayCashier(instruction);
    case CardPayChannel.wechat:
    case CardPayChannel.unionpay:
    case CardPayChannel.other:
    case CardPayChannel.unknown:
      return CardPayLaunchResult.unsupported;
  }
}

Future<CardPayLaunchResult> launchAlipayCashier(
  CardPayInstruction instruction,
) async {
  // 实测（2026-11-25，HyperOS）：收银台 https 地址只会落到系统浏览器，
  // 真正把支付宝拉到前台的是 `alipays://platformapi/startapp?...&url=`，
  // 因此 Android 上先试 scheme，再退回收银台地址。
  final app = instruction.alipayAppUri;
  if (Platform.isAndroid && app != null && await _open(app)) {
    return CardPayLaunchResult.app;
  }
  final cashier = instruction.alipayCashier;
  if (cashier != null && await _open(cashier)) {
    return CardPayLaunchResult.cashier;
  }
  if (!Platform.isAndroid && app != null && await _open(app)) {
    return CardPayLaunchResult.app;
  }
  return CardPayLaunchResult.failed;
}

Future<bool> _open(Uri uri) async {
  try {
    return await launchUrl(uri, mode: LaunchMode.externalApplication);
  } catch (_) {
    return false;
  }
}
