/// 校园卡（小灵龙）H5 的入口地址拼装，字段取自
/// `synjones.commerce.a.h` 与 `WebLoginActivity`（tasks/2026-11-24-xiaolinglong-re/01-analysis.md §4.2）。
///
/// 基址不是 `ecard.xmu.edu.cn`：那是校外解析到备案占位机（210.34.0.61）的老域名。
/// 校方中央配置 `findschoolconfig.do`（schoolId=9910384）里 `schoolH5Url` 给的是
/// `https://ecardpay.xmu.edu.cn/`，公网可达（见 11-relay-and-real-h5-host.md）。
library;

const campusCardH5Origin = 'https://ecardpay.xmu.edu.cn';
const campusCardAppVersionName = '1.4.7';
const campusCardAppVersionCode = '10407';

/// 学生在小灵龙里看到的四个 Tab 都在这两个页面上。
const campusCardServicePath = '/PPage/service';
const campusCardLoginPath = '/Phone/Login';

/// 账户页：卡面、余额与充值入口都在这一页（原生「我的账户」也指向它）。
const campusCardAccountPath = '/PPage/Account';

Map<String, String> campusCardCommonParams({
  String? token,
  String? imei,
  DateTime? now,
}) {
  final stamp = now ?? DateTime.now();
  return <String, String>{
    'sourcetype': (token == null || token.isEmpty) ? '0' : token,
    'imei': imei ?? '',
    'lang': 'zh_CN',
    'time': _timestamp(stamp),
    'versionName': campusCardAppVersionName,
    'versionCode': campusCardAppVersionCode,
    'clientType': '1',
  };
}

/// 登录页。`md5string` 由 `libJniQrCodeSign.so` 的白盒签名生成，Flutter 侧拿不到，
/// 因此这里不下发；原生业务使用已核对的 cassyno 会话与 API，本入口仅用于独立开发采集。
Uri campusCardLoginUri({String? token, String? imei, DateTime? now}) {
  final params = campusCardCommonParams(token: token, imei: imei, now: now);
  return Uri.parse(
    campusCardH5Origin + campusCardLoginPath,
  ).replace(queryParameters: params);
}

Uri campusCardServiceUri({String? token, String? imei, DateTime? now}) {
  final params = campusCardCommonParams(token: token, imei: imei, now: now);
  return Uri.parse(
    campusCardH5Origin + campusCardServicePath,
  ).replace(queryParameters: params);
}

Uri campusCardAccountUri({String? token, String? imei, DateTime? now}) {
  final params = campusCardCommonParams(token: token, imei: imei, now: now);
  return Uri.parse(
    campusCardH5Origin + campusCardAccountPath,
  ).replace(queryParameters: params);
}

String _timestamp(DateTime value) {
  String two(int v) => v.toString().padLeft(2, '0');
  return '${value.year}${two(value.month)}${two(value.day)}'
      '${two(value.hour)}${two(value.minute)}${two(value.second)}';
}

/// 桥里 `openPage` 给的是相对路径（原生会前缀 `api.a.b()`），这里补成绝对地址。
Uri campusCardResolvePage(String raw) {
  final trimmed = raw.trim();
  if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) {
    return Uri.parse(trimmed);
  }
  final path = trimmed.startsWith('/') ? trimmed : '/$trimmed';
  return Uri.parse('$campusCardH5Origin$path');
}
