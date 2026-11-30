/// 开发模式采集：连上校园网后跑一次，把接入生活服务还缺的东西落成一份 JSON。
///
/// 只读：中央配置查询 + 页面内四个只读接口，没有任何写操作（不改密、不下单、不挂失）。
/// 产物写在应用支持目录 `card-captures/` 下，按时间戳命名，可直接拷走。
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pointycastle/export.dart';

import '../campus_card/campus_card_entry.dart';

const centralServiceBase = 'https://www.xzxpay.com.cn/xzxin_server/';

/// 中央服务的 token 签名（`utils/v.java` + `utils/af.java`）：
/// 参数按 key 排序取前三个，补 `xuefubao=xuefubao`，再整体排序拼成 `k=v&...`，
/// 取小写十六进制 SHA1。
String centralTokenFor(Map<String, String> params) {
  final sorted = params.keys.toList()..sort();
  final head = <String, String>{
    for (final key in sorted.take(3)) key: params[key]!,
  }..['xuefubao'] = 'xuefubao';
  final keys = head.keys.toList()..sort();
  final payload = keys.map((key) => '$key=${head[key]}').join('&');
  final digest = SHA1Digest().process(
    Uint8List.fromList(utf8.encode(payload)),
  );
  return digest
      .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
      .join();
}

class CentralConfigResult {
  const CentralConfigResult({
    required this.status,
    required this.body,
    this.schoolId,
  });

  final int status;
  final String body;
  final String? schoolId;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'status': status,
    'schoolId': schoolId,
    'body': _trim(body),
  };
}

String _trim(String value) =>
    value.length <= 200000 ? value : '${value.substring(0, 200000)}…(truncated)';

/// 中央配置：学校列表 → 找到厦大的 schoolid → 配置/菜单/大厅三类。校园网外一般 403。
Future<Map<String, dynamic>> captureCentralConfig({
  Dio? dio,
  String schoolName = '厦门大学',
  void Function(String step)? onStep,
}) async {
  final client =
      dio ??
      Dio(
        BaseOptions(
          connectTimeout: const Duration(seconds: 15),
          receiveTimeout: const Duration(seconds: 20),
          contentType: Headers.formUrlEncodedContentType,
          responseType: ResponseType.plain,
          validateStatus: (_) => true,
        ),
      );
  final out = <String, dynamic>{'base': centralServiceBase, 'steps': {}};

  Future<CentralConfigResult> call(
    String path,
    Map<String, String> params, {
    String? schoolId,
  }) async {
    final fields = <String, String>{...params};
    final token = centralTokenFor(fields);
    try {
      final response = await client.post<dynamic>(
        '$centralServiceBase$path',
        data: <String, String>{...fields, 'token': token},
      );
      final body = '${response.data ?? ''}';
      return CentralConfigResult(
        status: response.statusCode ?? 0,
        body: body,
        schoolId: schoolId,
      );
    } catch (error) {
      return CentralConfigResult(
        status: -1,
        body: 'request failed: $error',
        schoolId: schoolId,
      );
    }
  }

  onStep?.call('学校列表');
  final schools = await call('school_info/generalSchool.do', const {});
  (out['steps'] as Map)['schools'] = schools.toJson();

  final schoolId = _findSchoolId(schools.body, schoolName);
  out['schoolId'] = schoolId;
  if (schoolId == null) {
    out['note'] = '学校列表里没找到「$schoolName」，后面的配置请求已跳过';
    return out;
  }

  onStep?.call('学校配置');
  (out['steps'] as Map)['schoolConfig'] = (await call('sys_config/findschoolconfig.do', {
    'schoolid': schoolId,
    'app_type': '1002',
  }, schoolId: schoolId)).toJson();

  onStep?.call('菜单配置');
  (out['steps'] as Map)['menuConfig'] = (await call('sys_config/findmenuconfig.do', {
    'schoolid': schoolId,
    'vs': campusCardAppVersionCode,
  }, schoolId: schoolId)).toJson();

  onStep?.call('大厅配置');
  (out['steps'] as Map)['pageConfig'] = (await call('sys_config/findallpageconfig.do', {
    'schoolid': schoolId,
    'vs': campusCardAppVersionCode,
  }, schoolId: schoolId)).toJson();

  return out;
}

String? _findSchoolId(String body, String name) {
  try {
    final decoded = jsonDecode(body);
    final data = decoded is Map ? decoded['data'] : null;
    if (data is! List) return null;
    for (final row in data) {
      if (row is! Map) continue;
      final title = '${row['school_name'] ?? row['schoolName'] ?? row['name'] ?? ''}';
      if (title.contains(name)) {
        return '${row['school_id'] ?? row['schoolId'] ?? row['id'] ?? ''}';
      }
    }
  } catch (_) {}
  return null;
}

Future<Directory> cardCaptureDirectory() async {
  final base = await getApplicationSupportDirectory();
  final directory = Directory('${base.path}/card-captures');
  await directory.create(recursive: true);
  return directory;
}

/// 写一份采集结果，返回文件路径。
Future<String> saveCardCapture(Map<String, dynamic> capture) async {
  final directory = await cardCaptureDirectory();
  final now = DateTime.now();
  String two(int v) => v.toString().padLeft(2, '0');
  final name =
      'card_capture_${now.year}${two(now.month)}${two(now.day)}_'
      '${two(now.hour)}${two(now.minute)}${two(now.second)}.json';
  final file = File('${directory.path}/$name');
  await file.writeAsString(
    const JsonEncoder.withIndent('  ').convert(capture),
    flush: true,
  );
  return file.path;
}
