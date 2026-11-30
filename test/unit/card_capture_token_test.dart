import 'package:flutter_test/flutter_test.dart';
import 'package:xmu_rollcall/features/lifestyle/card_capture.dart';

/// 期望值由 .NET 的 SHA1 独立算出，用来交叉验证 Dart 侧的签名实现：
/// 参数按 key 排序取前三个 → 补 xuefubao=xuefubao → 整体排序拼 `k=v&…` → 小写 SHA1。
void main() {
  test('空参数只剩 xuefubao', () {
    expect(
      centralTokenFor(const <String, String>{}),
      '83bdcacb128b75fef85f8a2ad9e070c8bd23f7ac',
    );
  });

  test('学校配置参数按字典序参与签名', () {
    expect(
      centralTokenFor({'schoolid': '1', 'app_type': '1002'}),
      'b593272f7e029cfbb20f41ccd6c624e3b84e5cfc',
    );
  });

  test('只取前三个键', () {
    expect(
      centralTokenFor({'schoolid': '9912719', 'vs': '10407'}),
      '2f20066fc2668ab29c8e12021a1dac7044671d56',
    );
  });

  test('只签名排序后的前三个键，第四个起不参与', () {
    expect(
      centralTokenFor({
        'schoolid': '1',
        'app_type': '1002',
        'aaa': 'z',
        'zzz': 'y',
      }),
      centralTokenFor({'app_type': '1002', 'aaa': 'z', 'schoolid': '1'}),
    );
  });
}
