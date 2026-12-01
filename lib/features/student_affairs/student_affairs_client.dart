import 'package:cookie_jar/cookie_jar.dart';
import 'package:dio/dio.dart';
import 'package:dio_cookie_manager/dio_cookie_manager.dart';
import 'package:xmu_rollcall/core/network/rate_limiter.dart';
import 'package:xmu_rollcall/core/network/tron_endpoints.dart';
import 'package:xmu_rollcall/features/auth/ids_auth.dart';
import 'student_affairs_models.dart';
export 'student_affairs_models.dart';

({List<XmuxgProcessInstance> items, int total}) parseXmuxgProcesses(
  Object? raw,
) {
  final body = studentAffairsMap(raw);
  if (body['state'] == false) {
    final msg = '${body['message'] ?? body['msg'] ?? ''}'.trim();
    throw FormatException(msg.isEmpty ? '无法读取我的申请列表' : msg);
  }
  final data = body['data'];
  final items = <XmuxgProcessInstance>[
    if (data is List)
      for (final entry in data)
        if (entry is Map)
          XmuxgProcessInstance.fromJson(Map<String, dynamic>.from(entry)),
  ];
  final totalRaw = body['total'];
  final total = totalRaw is int
      ? totalRaw
      : (totalRaw is num ? totalRaw.toInt() : items.length);
  return (items: items, total: total);
}

({List<XmuxgTodoTask> items, int total}) parseXmuxgTodos(Object? raw) {
  final body = studentAffairsMap(raw);
  if (body['state'] == false) {
    final msg = '${body['message'] ?? body['msg'] ?? ''}'.trim();
    throw FormatException(msg.isEmpty ? '无法读取待办事项' : msg);
  }
  final data = body['data'];
  if (data is List) {
    final items = [
      for (final entry in data)
        if (entry is Map)
          XmuxgTodoTask.fromJson(Map<String, dynamic>.from(entry)),
    ];
    return (items: items, total: items.length);
  }
  if (data is! Map) {
    return (items: const [], total: 0);
  }
  final page = Map<String, dynamic>.from(data);
  final content = page['content'];
  final items = <XmuxgTodoTask>[
    if (content is List)
      for (final entry in content)
        if (entry is Map)
          XmuxgTodoTask.fromJson(Map<String, dynamic>.from(entry)),
  ];
  final totalRaw = page['totalElements'];
  final total = totalRaw is int
      ? totalRaw
      : (totalRaw is num ? totalRaw.toInt() : items.length);
  return (items: items, total: total);
}

List<XmuxgMenuItem> parseXmuxgMenus(Object? raw) {
  final body = studentAffairsMap(raw);
  if (body['state'] == false) {
    final msg = '${body['message'] ?? body['msg'] ?? ''}'.trim();
    throw FormatException(msg.isEmpty ? '无法读取学工服务菜单' : msg);
  }
  final data = body['data'];
  if (data is! List) return const [];
  final items = <XmuxgMenuItem>[
    for (final entry in data)
      if (entry is Map)
        XmuxgMenuItem.fromJson(Map<String, dynamic>.from(entry)),
  ];
  items.sort((a, b) => a.sort.compareTo(b.sort));
  return items;
}

class StudentAffairsClient {
  StudentAffairsClient({Dio? dio, RateLimiter? limiter})
    : dio = dio ?? Dio(),
      limiter = limiter ?? RateLimiter() {
    this.dio.interceptors.add(CookieManager(jar));
    this.dio.options.connectTimeout = const Duration(seconds: 20);
    this.dio.options.receiveTimeout = const Duration(seconds: 35);
  }

  static final origin = Uri.parse('https://xmuxg.xmu.edu.cn');
  static final casLoginUrl = origin.resolve('/login/cas/xmu');
  static final messageBoxUrl = origin.resolve('/messageBox/myMessage');

  static const _allowedHosts = {'xmuxg.xmu.edu.cn', 'ids.xmu.edu.cn'};

  final Dio dio;
  final RateLimiter limiter;
  final jar = CookieJar();
  Future<bool> Function()? identityGuard;

  String? _username;
  bool _authenticated = false;
  Future<void>? _connecting;

  Future<void> _guard() async {
    if (identityGuard != null && !await identityGuard!()) {
      throw StateError('账号已切换');
    }
  }

  Future<Response<dynamic>> _hop(
    String method,
    Uri uri, {
    Object? data,
    String? contentType,
    Map<String, String>? extraHeaders,
  }) async {
    if (uri.scheme != 'https' || !_allowedHosts.contains(uri.host)) {
      throw const FormatException('学工平台登录地址异常');
    }
    final result = await limiter.schedule(() async {
      await _guard();
      return dio.requestUri<dynamic>(
        uri,
        data: data,
        options: Options(
          method: method,
          contentType: contentType,
          responseType: ResponseType.plain,
          followRedirects: false,
          validateStatus: (s) => s != null && s < 500,
          headers: {
            'User-Agent': TronEndpoints.userAgent,
            'Accept': 'application/json, text/plain, */*',
            ...?extraHeaders,
          },
        ),
      );
    });
    await _guard();
    return result;
  }

  Future<void> connect({
    required String username,
    String? password,
    CookieJar? sso,
  }) {
    if (_username != null && _username != username) {
      throw const FormatException('学工会话与所选账号不一致');
    }
    return _connecting ??= _connect(
      username,
      password,
      sso,
    ).whenComplete(() => _connecting = null);
  }

  Future<void> _connect(
    String username,
    String? password,
    CookieJar? sso,
  ) async {
    if (_authenticated) return;
    final ids = Uri.parse('https://ids.xmu.edu.cn/authserver/login');
    if (sso != null) {
      await jar.saveFromResponse(ids, await sso.loadForRequest(ids));
    }
    var uri = ids.replace(queryParameters: {'service': casLoginUrl.toString()});
    var submitted = false;
    for (var i = 0; i < 16; i++) {
      final response = await _hop('GET', uri);
      final html = '${response.data ?? ''}';
      if (uri.host == ids.host && html.contains('pwdEncryptSalt')) {
        if (submitted || password == null) {
          throw const FormatException('请重新登录所选账号以连接学工平台');
        }
        submitted = true;
        uri = await IdsAuth(
          _hop,
        ).submit(url: uri, html: html, username: username, password: password);
        continue;
      }
      final location = response.headers.value('location');
      if (location != null &&
          {301, 302, 303, 307, 308}.contains(response.statusCode)) {
        var next = uri.resolve(location);
        if (next.scheme == 'http' && _allowedHosts.contains(next.host)) {
          next = next.replace(scheme: 'https');
        }
        uri = next;
        continue;
      }
      if (uri.host == origin.host &&
          response.statusCode == 200 &&
          !uri.path.toLowerCase().endsWith('/login')) {
        _authenticated = true;
        _username = username;
        return;
      }
      throw const FormatException('学工平台登录未完成，请更新后重试');
    }
    throw const FormatException('学工平台登录跳转过多');
  }

  Future<Object?> _getJson(String path, {Map<String, String>? query}) async {
    final uri = origin.resolve(path).replace(queryParameters: query);
    final response = await _hop('GET', uri);
    if (response.statusCode == 401 || response.statusCode == 403) {
      _authenticated = false;
      throw const FormatException('学工会话已过期，请刷新重试');
    }
    if ({301, 302, 303, 307, 308}.contains(response.statusCode)) {
      _authenticated = false;
      throw const FormatException('学工会话已过期，请刷新重试');
    }
    if (response.statusCode != 200) {
      throw const FormatException('学工平台暂时不可用');
    }
    return response.data;
  }

  Future<StudentAffairsSnapshot> fetchSnapshot() async {
    var processes = const <XmuxgProcessInstance>[];
    var processTotal = 0;
    var todos = const <XmuxgTodoTask>[];
    var todoTotal = 0;
    var menus = const <XmuxgMenuItem>[];
    final warnings = <String>[];
    Object? firstError;
    var succeeded = 0;

    try {
      final raw = await _getJson(
        '/table-data/processEngine/myProcessInstances',
        query: const {'page': '1', 'size': '20'},
      );
      final parsed = parseXmuxgProcesses(raw);
      processes = parsed.items;
      processTotal = parsed.total;
      succeeded++;
    } on StateError {
      rethrow;
    } catch (e) {
      firstError ??= e;
      warnings.add('我的申请暂未获取成功');
    }

    try {
      final raw = await _getJson(
        '/api/processEngine/tasks/todo/transfer/page',
        query: const {'page': '1', 'size': '20'},
      );
      final parsed = parseXmuxgTodos(raw);
      todos = parsed.items;
      todoTotal = parsed.total;
      succeeded++;
    } on StateError {
      rethrow;
    } catch (e) {
      firstError ??= e;
      warnings.add('待办事项暂未获取成功');
    }

    try {
      final raw = await _getJson('/api/currentUser/menus');
      menus = parseXmuxgMenus(raw);
      succeeded++;
    } on StateError {
      rethrow;
    } catch (e) {
      firstError ??= e;
      warnings.add('快捷服务菜单暂未获取成功');
    }

    if (succeeded == 0 && firstError != null) {
      throw firstError;
    }

    return StudentAffairsSnapshot(
      processes: processes,
      processTotal: processTotal,
      todos: todos,
      todoTotal: todoTotal,
      menus: menus,
      partialWarnings: warnings,
    );
  }

  void close() {
    dio.close();
  }
}
