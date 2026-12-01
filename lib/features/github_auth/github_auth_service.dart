import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:window_manager/window_manager.dart';
import 'package:xmu_rollcall/platform/platform_hooks.dart';

/// Authenticated GitHub account snapshot returned after OAuth or PAT verification.
class GithubAccountInfo {
  const GithubAccountInfo({
    required this.token,
    required this.login,
    this.avatarUrl,
  });

  final String token;
  final String login;
  final String? avatarUrl;
}

/// Handles GitHub browser OAuth (PKCE + local loopback callback on desktop),
/// PAT verification, and one-tap repository starring for `MidiAug/xmu-rollcall`.
class GithubAuthService {
  GithubAuthService({
    Dio? dio,
    String? clientId,
    Future<bool> Function(Uri url)? launchExternalUrl,
  }) : _dio =
           dio ??
           Dio(
             BaseOptions(
               connectTimeout: const Duration(seconds: 12),
               receiveTimeout: const Duration(seconds: 15),
               validateStatus: (status) => status != null && status < 500,
             ),
           ),
       _clientId = clientId ?? configuredClientId,
       _launchExternalUrl =
           launchExternalUrl ??
           ((uri) => launchUrl(uri, mode: LaunchMode.externalApplication));

  /// Optional public GitHub App / OAuth Client ID injected at build time:
  /// `--dart-define=GITHUB_CLIENT_ID=Iv23li...`
  static const configuredClientId = String.fromEnvironment('GITHUB_CLIENT_ID');

  static const projectOwner = 'MidiAug';
  static const projectRepo = 'xmu-rollcall';

  final Dio _dio;
  final String _clientId;
  final Future<bool> Function(Uri url) _launchExternalUrl;

  bool get hasOAuthClientId => _clientId.trim().isNotEmpty;

  /// Generates a URL-safe RFC 7636 PKCE verifier.
  static String generateCodeVerifier() {
    final rng = Random.secure();
    final bytes = List<int>.generate(32, (_) => rng.nextInt(256));
    return base64UrlEncode(bytes).replaceAll('=', '');
  }

  /// Computes the S256 PKCE challenge for [verifier].
  static String computeCodeChallenge(String verifier) {
    final digest = sha256.convert(utf8.encode(verifier));
    return base64UrlEncode(digest.bytes).replaceAll('=', '');
  }

  /// Generates an unpredictable CSRF state parameter.
  static String generateState() {
    final rng = Random.secure();
    final bytes = List<int>.generate(18, (_) => rng.nextInt(256));
    return base64UrlEncode(bytes).replaceAll('=', '');
  }

  /// Opens the system browser to GitHub OAuth with PKCE and waits on a local
  /// loopback HTTP callback (`http://127.0.0.1:<port>/callback`).
  Future<GithubAccountInfo> authorizeViaBrowser({
    Duration timeout = const Duration(minutes: 3),
  }) async {
    if (!hasOAuthClientId) {
      throw StateError(
        '当前安装包尚未配置 GITHUB_CLIENT_ID，请先在下方使用 GitHub Token 绑定，或在构建时注入 --dart-define=GITHUB_CLIENT_ID=...',
      );
    }
    final verifier = generateCodeVerifier();
    final challenge = computeCodeChallenge(verifier);
    final state = generateState();

    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final redirectUri = 'http://127.0.0.1:${server.port}/callback';
    final authUri = Uri.https('github.com', '/login/oauth/authorize', {
      'client_id': _clientId.trim(),
      'redirect_uri': redirectUri,
      'scope': 'public_repo',
      'state': state,
      'code_challenge': challenge,
      'code_challenge_method': 'S256',
    });

    final codeCompleter = Completer<String>();
    final sub = server.listen((request) async {
      if (request.uri.path != '/callback') {
        request.response.statusCode = HttpStatus.notFound;
        await request.response.close();
        return;
      }
      final params = request.uri.queryParameters;
      final returnedState = params['state'];
      final code = params['code'];
      final error = params['error'];

      request.response.headers.contentType = ContentType.html;
      if (error != null) {
        request.response.write(_callbackHtml(
          title: '已取消授权',
          detail: '你取消了 GitHub 授权，可以关闭此页面并返回厦大签到。',
          success: false,
        ));
        await request.response.close();
        if (!codeCompleter.isCompleted) {
          codeCompleter.completeError(StateError('已取消 GitHub 授权'));
        }
        return;
      }
      if (returnedState != state || code == null || code.isEmpty) {
        request.response.write(_callbackHtml(
          title: '授权校验失败',
          detail: '回调状态不匹配，请回到软件重试。',
          success: false,
        ));
        await request.response.close();
        if (!codeCompleter.isCompleted) {
          codeCompleter.completeError(StateError('GitHub 授权回调校验失败'));
        }
        return;
      }

      request.response.write(_callbackHtml(
        title: 'GitHub 授权成功',
        detail: '正在返回厦大签到，你可以安全关闭此浏览器标签页。',
        success: true,
      ));
      await request.response.close();
      if (!codeCompleter.isCompleted) {
        codeCompleter.complete(code);
      }
    });

    try {
      final launched = await _launchExternalUrl(authUri);
      if (!launched) {
        throw StateError('无法打开系统浏览器进行 GitHub 授权');
      }
      final code = await codeCompleter.future.timeout(
        timeout,
        onTimeout: () => throw TimeoutException('等待浏览器授权超时，请重试'),
      );
      if (PlatformHooks.isWindows) {
        try {
          await windowManager.show();
          await windowManager.focus();
        } catch (_) {}
      }
      final token = await _exchangeCodeForToken(
        code: code,
        redirectUri: redirectUri,
        codeVerifier: verifier,
      );
      return await verifyAccessToken(token);
    } finally {
      await sub.cancel();
      await server.close(force: true);
    }
  }

  Future<String> _exchangeCodeForToken({
    required String code,
    required String redirectUri,
    required String codeVerifier,
  }) async {
    final response = await _dio.post<dynamic>(
      'https://github.com/login/oauth/access_token',
      data: <String, String>{
        'client_id': _clientId.trim(),
        'code': code,
        'redirect_uri': redirectUri,
        'code_verifier': codeVerifier,
      },
      options: Options(
        headers: const <String, String>{'Accept': 'application/json'},
      ),
    );
    final data = _asMap(response.data);
    final token = (data?['access_token'] as String?)?.trim() ?? '';
    if (token.isEmpty) {
      final desc = data?['error_description'] as String?;
      throw StateError(desc ?? '未能获取 GitHub 访问令牌');
    }
    return token;
  }

  /// Verifies a GitHub OAuth token or personal access token via `/user`.
  Future<GithubAccountInfo> verifyAccessToken(String rawToken) async {
    final token = rawToken.trim();
    if (token.isEmpty) {
      throw const FormatException('Token 不能为空');
    }
    final response = await _dio.get<dynamic>(
      'https://api.github.com/user',
      options: Options(headers: _authHeaders(token)),
    );
    if (response.statusCode != 200) {
      throw StateError('GitHub 令牌无效或已过期（HTTP ${response.statusCode}）');
    }
    final data = _asMap(response.data);
    final login = (data?['login'] as String?)?.trim() ?? '';
    if (login.isEmpty) {
      throw const FormatException('无法读取 GitHub 用户名');
    }
    return GithubAccountInfo(
      token: token,
      login: login,
      avatarUrl: data?['avatar_url'] as String?,
    );
  }

  /// Returns `true` if the authenticated user already starred `MidiAug/xmu-rollcall`.
  Future<bool> checkProjectStarred(String token) async {
    final response = await _dio.get<dynamic>(
      'https://api.github.com/user/starred/$projectOwner/$projectRepo',
      options: Options(headers: _authHeaders(token)),
    );
    if (response.statusCode == 204) return true;
    if (response.statusCode == 404) return false;
    throw StateError('无法检查 Star 状态（HTTP ${response.statusCode}）');
  }

  /// Stars `MidiAug/xmu-rollcall` on behalf of the authenticated user.
  Future<void> starProject(String token) async {
    final response = await _dio.put<dynamic>(
      'https://api.github.com/user/starred/$projectOwner/$projectRepo',
      options: Options(
        headers: <String, String>{
          ..._authHeaders(token),
          'Content-Length': '0',
        },
      ),
    );
    if (response.statusCode != 204 && response.statusCode != 200) {
      throw StateError('点 Star 失败（HTTP ${response.statusCode}），请确认令牌具有公开仓库权限');
    }
  }

  Map<String, String> _authHeaders(String token) => <String, String>{
    'Accept': 'application/vnd.github+json',
    'Authorization': 'Bearer $token',
    'X-GitHub-Api-Version': '2022-11-28',
  };

  Map<String, dynamic>? _asMap(dynamic data) {
    if (data is Map) return Map<String, dynamic>.from(data);
    if (data is String && data.isNotEmpty) {
      final decoded = jsonDecode(data);
      if (decoded is Map) return Map<String, dynamic>.from(decoded);
    }
    return null;
  }

  String _callbackHtml({
    required String title,
    required String detail,
    required bool success,
  }) =>
      '''<!DOCTYPE html>
<html lang="zh-CN">
<head>
<meta charset="utf-8" />
<meta name="viewport" content="width=device-width,initial-scale=1" />
<title>$title</title>
<style>
  body { margin: 0; font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", sans-serif;
         background: #F3F5F9; color: #121826; display: grid; place-items: center; min-height: 100vh; }
  .card { background: #FFFFFF; border: 1px solid #DFE5F0; border-radius: 20px; padding: 32px 36px;
          max-width: 420px; text-align: center; box-shadow: 0 12px 32px rgba(18,24,38,0.06); }
  .badge { width: 44px; height: 44px; border-radius: 14px; margin: 0 auto 16px; display: grid;
           place-items: center; font-size: 20px; font-weight: 600;
           background: ${success ? '#E8F6EE' : '#FDF0F0'}; color: ${success ? '#047847' : '#C53030'}; }
  h1 { margin: 0 0 8px; font-size: 19px; font-weight: 600; }
  p { margin: 0; font-size: 14px; color: #5E697C; line-height: 1.6; }
</style>
</head>
<body>
  <div class="card">
    <div class="badge">${success ? '✓' : '!'}</div>
    <h1>$title</h1>
    <p>$detail</p>
  </div>
  ${success ? '<script>setTimeout(() => { try { window.close(); } catch (_) {} }, 1200);</script>' : ''}
</body>
</html>''';
}
