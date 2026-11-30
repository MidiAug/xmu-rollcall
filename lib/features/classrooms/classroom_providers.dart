import 'dart:async';
import 'dart:convert';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xmu_rollcall/core/cache/cache_policy.dart';
import 'package:xmu_rollcall/core/cache/cache_registry.dart';
import 'package:xmu_rollcall/core/cache/scoped_swr_notifier.dart';
import 'package:xmu_rollcall/features/academic/academic_access.dart';
import 'package:xmu_rollcall/features/browser/browser_session.dart';
import 'classroom_client.dart';
export 'classroom_client.dart';

String classroomCacheKey(BrowserIdentity v) =>
    'classrooms_v1_${v.ownerId}_${v.userId}';
String classroomPrefsKey(BrowserIdentity v) =>
    'classrooms_prefs_v1_${v.ownerId}_${v.userId}';

class ClassroomShortcutPrefs {
  const ClassroomShortcutPrefs({
    this.campusId,
    this.campusName,
    this.buildingId,
    this.buildingName,
    this.lastFeatureName,
  });

  final String? campusId, campusName, buildingId, buildingName, lastFeatureName;

  factory ClassroomShortcutPrefs.fromJson(Map<String, dynamic> json) =>
      ClassroomShortcutPrefs(
        campusId: json['campusId'] as String?,
        campusName: json['campusName'] as String?,
        buildingId: json['buildingId'] as String?,
        buildingName: json['buildingName'] as String?,
        lastFeatureName: json['lastFeatureName'] as String?,
      );

  Map<String, dynamic> toJson() => {
    'campusId': campusId,
    'campusName': campusName,
    'buildingId': buildingId,
    'buildingName': buildingName,
    'lastFeatureName': lastFeatureName,
  };

  ClassroomShortcutPrefs copyWith({
    String? campusId,
    String? campusName,
    String? buildingId,
    String? buildingName,
    String? lastFeatureName,
    bool clearBuilding = false,
  }) => ClassroomShortcutPrefs(
    campusId: campusId ?? this.campusId,
    campusName: campusName ?? this.campusName,
    buildingId: clearBuilding ? null : (buildingId ?? this.buildingId),
    buildingName: clearBuilding ? null : (buildingName ?? this.buildingName),
    lastFeatureName: lastFeatureName ?? this.lastFeatureName,
  );
}

final classroomPrefsProvider =
    NotifierProvider<ClassroomPrefsNotifier, ClassroomShortcutPrefs>(
      ClassroomPrefsNotifier.new,
    );

class ClassroomPrefsNotifier extends Notifier<ClassroomShortcutPrefs> {
  late BrowserIdentity _identity;

  @override
  ClassroomShortcutPrefs build() {
    _identity = ref.watch(browserIdentityProvider);
    if (_identity.userId != null) {
      unawaited(_restore(_identity));
    }
    return const ClassroomShortcutPrefs();
  }

  Future<void> _restore(BrowserIdentity identity) async {
    final p = await SharedPreferences.getInstance();
    if (ref.read(browserIdentityProvider) != identity) return;
    final raw = p.getString(classroomPrefsKey(identity));
    if (raw == null || raw.isEmpty) return;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        state = ClassroomShortcutPrefs.fromJson(
          Map<String, dynamic>.from(decoded),
        );
      }
    } on FormatException {
      /* Ignore corrupted prefs. */
    }
  }

  Future<void> rememberPlace({
    String? campusId,
    String? campusName,
    String? buildingId,
    String? buildingName,
    String? lastFeatureName,
    bool clearBuilding = false,
  }) async {
    final identity = _identity;
    if (identity.userId == null) return;
    final next = state.copyWith(
      campusId: campusId,
      campusName: campusName,
      buildingId: buildingId,
      buildingName: buildingName,
      lastFeatureName: lastFeatureName,
      clearBuilding: clearBuilding,
    );
    state = next;
    final p = await SharedPreferences.getInstance();
    if (ref.read(browserIdentityProvider) != identity) return;
    await p.setString(classroomPrefsKey(identity), jsonEncode(next.toJson()));
  }
}

final classroomClientFactoryProvider = Provider<ClassroomClient Function()>(
  (ref) => ClassroomClient.new,
);

final classroomProvider =
    AsyncNotifierProvider.autoDispose<ClassroomNotifier, ClassroomHome>(
      ClassroomNotifier.new,
    );

class ClassroomNotifier extends ScopedSwrNotifier<ClassroomHome> {
  ClassroomClient? _client;

  @override
  CacheDomain get domain => CacheDomain.classrooms;

  @override
  String formatError(Object error) =>
      error is FormatException ? error.message : '教室更新失败，请稍后重试';

  @override
  void onIdentityReset(BrowserIdentity next) {
    _client?.close();
    _client = null;
  }

  @override
  void onDisposeResources() {
    _client?.close();
    _client = null;
  }

  @override
  Future<ScopedCacheHit<ClassroomHome>?> readCache(
    BrowserIdentity identity,
  ) async {
    final p = await SharedPreferences.getInstance();
    final raw = p.getString(classroomCacheKey(identity));
    if (raw == null) return null;
    try {
      final v = classroomMap(raw);
      final home = ClassroomHome.fromJson(classroomMap(v['home']));
      final stamp = DateTime.parse(v['fetchedAt'] as String);
      return ScopedCacheHit(value: home, fetchedAt: stamp);
    } on FormatException {
      return null;
    }
  }

  @override
  Duration freshFor(ClassroomHome value, DateTime now) =>
      CachePolicy.classroomsFreshFor;

  @override
  String? computeContentHash(ClassroomHome value) => jsonEncode(value.toJson());

  @override
  Future<ClassroomHome> fetchRemote(
    int revision,
    BrowserIdentity identity,
  ) async {
    final c = await _connected(revision);
    return c.home();
  }

  @override
  Future<void> writeCache(
    int revision,
    BrowserIdentity identity,
    ClassroomHome value,
    DateTime fetchedAt,
  ) async {
    final p = await SharedPreferences.getInstance();
    if (!isCurrent(revision)) throw StateError('账号已切换');
    await p.setString(
      classroomCacheKey(identity),
      jsonEncode({
        'home': value.toJson(),
        'fetchedAt': fetchedAt.toIso8601String(),
      }),
    );
  }

  Future<ClassroomClient> _connected(int r) async {
    final access = await ref.read(academicIdentityResolverProvider)(
      identity.userId!,
    );
    if (!isCurrent(r)) throw StateError('账号已切换');
    if (access == null || access.username == null) {
      throw const FormatException('请重新登录所选账号以连接厦大教室');
    }
    final c = _client ??= ref.read(classroomClientFactoryProvider)();
    c.identityGuard = () async => isCurrent(r) && await access.isCurrent();
    await c.connect(
      username: access.username!,
      password: access.password,
      sso: access.sso,
    );
    if (!isCurrent(r) || !await access.isCurrent()) throw StateError('账号已切换');
    return c;
  }

  Future<T> run<T>(Future<T> Function(ClassroomClient) call) async {
    final r = currentRevision;
    final c = await _connected(r);
    final result = await call(c);
    if (!isCurrent(r)) throw StateError('账号已切换');
    return result;
  }
}
