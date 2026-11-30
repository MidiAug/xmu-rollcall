import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'life_service_balance.dart';

/// 生活服务数值的本地快照，按账号隔离，格式与其它 SWR 缓存一致：
/// 只存最后读到的值和读取时间，重启后先显示它，再等页面里的新值。
String lifeServiceCacheKey(int uid) => 'life_v1_$uid';

Future<LifeServiceSnapshot?> readLifeServiceCache(int uid) async {
  try {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(lifeServiceCacheKey(uid));
    if (raw == null || raw.isEmpty) return null;
    final decoded = jsonDecode(raw);
    if (decoded is! Map) return null;
    return LifeServiceSnapshot.fromJson(Map<String, dynamic>.from(decoded));
  } catch (_) {
    return null;
  }
}

Future<void> writeLifeServiceCache(int uid, LifeServiceSnapshot snapshot) async {
  final prefs = await SharedPreferences.getInstance();
  await prefs.setString(lifeServiceCacheKey(uid), jsonEncode(snapshot.toJson()));
}

Future<void> clearLifeServiceCache(int uid) async {
  final prefs = await SharedPreferences.getInstance();
  await prefs.remove(lifeServiceCacheKey(uid));
}
