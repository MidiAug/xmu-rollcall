import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:xmu_rollcall/app/app_toast.dart';
import 'package:xmu_rollcall/app/chrome.dart';
import 'package:xmu_rollcall/core/theme/app_tokens.dart';
import 'package:xmu_rollcall/features/browser/browser_environment.dart';
import 'package:xmu_rollcall/features/browser/browser_preferences.dart';
import 'package:xmu_rollcall/features/browser/browser_session.dart';
import 'package:xmu_rollcall/features/browser/campus_web_page.dart'
    show CampusWebFrame;
import 'package:xmu_rollcall/features/lifestyle/card_capture.dart';
import 'package:xmu_rollcall/features/lifestyle/life_service_balance.dart';

import 'card_pay_instruction.dart';
import 'card_pay_launcher.dart';
import 'campus_card_entry.dart';

/// 小灵龙 H5 期望的 `window.AndroidFunc`。原生是 `JSOpenPageInterface`
/// （FUNC_PTR = "AndroidFunc"），这里把它转成 Flutter handler。
/// `saveValues`/`readValues` 在原生侧写 SharedPreferences（键前缀 tem_web_value），
/// 容器里只做页面内存储，跨页面的登录态仍由 WebView cookie 承担。
const _cardBridgeShim = '''
(function () {
  if (window.__xmuCardBridge) return;
  window.__xmuCardBridge = true;
  var values = {};
  function call(name, payload) {
    try {
      window.flutter_inappwebview.callHandler(
        'cardBridge', name, payload == null ? '' : String(payload));
    } catch (e) {}
  }
  window.AndroidFunc = {
    SynObject: function (s) { call('SynObject', s); },
    ForAliPayText: function (s) { call('ForAliPayText', s); },
    ForWeChatText: function (s) { call('ForWeChatText', s); },
    openPage: function (s) { call('openPage', s); },
    openTitlePage: function (s) { call('openTitlePage', s); },
    openPay: function (s) { call('openPay', s); },
    Common: function (s) { call('Common', s); },
    OpenScan: function (s) { call('OpenScan', s); },
    openScanFunction: function (s) { call('openScanFunction', s); },
    SharedCommon: function (s) { call('SharedCommon', s); },
    giveAccount: function (s) { call('giveAccount', s); },
    cutPage: function (s) { call('cutPage', s); },
    refreshServiceCenter: function () { call('refreshServiceCenter', ''); },
    saveValues: function (k, v) { values[String(k)] = String(v); },
    readValues: function (k) { return values[String(k)] || ''; }
  };
})();
''';

class CampusCardPage extends ConsumerStatefulWidget {
  const CampusCardPage({
    super.key,
    this.initialUrl,
    this.captureAfterLogin = false,
  });
  final Uri? initialUrl;

  /// 开发采集：登录成功后自动采集页面与只读接口（入口在「数据与诊断」）。
  final bool captureAfterLogin;

  @override
  ConsumerState<CampusCardPage> createState() => _CampusCardPageState();
}

class _CampusCardPageState extends ConsumerState<CampusCardPage> {
  late final BrowserIdentity _identity;
  late final Uri _entry;
  WebViewEnvironment? _environment;
  InAppWebViewController? _controller;
  bool _ready = false;
  bool _preparing = false;
  String? _error;
  double _progress = 0;

  /// 登录回调里拿到的会话信息：只在本页内存里用于开发采集，不落盘、不进日志。
  String? _token;
  String? _sno;
  String? _account;
  Completer<Map<String, dynamic>?>? _capture;
  bool _capturing = false;

  @override
  void initState() {
    super.initState();
    // 桥参数里带支付报文，插件调试日志会整段打印，容器内一律关闭。
    PlatformInAppWebViewController.debugLoggingSettings.enabled = false;
    PlatformWebViewEnvironment.debugLoggingSettings.enabled = false;
    _identity = ref.read(browserIdentityProvider);
    _entry = widget.initialUrl ?? campusCardLoginUri();
    unawaited(_prepare());
  }

  bool get _current =>
      mounted && ref.read(browserIdentityProvider) == _identity;

  Future<void> _prepare() async {
    if (_preparing) return;
    _preparing = true;
    try {
      if (!const {'http', 'https'}.contains(_entry.scheme)) {
        throw const FormatException('Invalid campus card URL');
      }
      if (Platform.isWindows) {
        final environment = await ref.read(
          browserEnvironmentProvider(browserProfileName(_identity)).future,
        );
        if (!_current) return;
        _environment = environment;
      }
      if (_current) {
        setState(() {
          _ready = true;
          _error = null;
        });
      }
    } catch (_) {
      if (_current) setState(() => _error = '校园卡页面暂时无法启动，请重试');
    } finally {
      _preparing = false;
    }
  }

  Future<void> _openExternal(Uri uri) async {
    try {
      if (await ref.read(websiteExternalLauncherProvider)(uri)) return;
    } catch (_) {}
    if (mounted && _current) AppToast.show(context, '无法打开外部应用');
  }

  Future<dynamic> _onBridge(List<dynamic> args) async {
    if (!_current) return null;
    final name = args.isNotEmpty ? '${args.first}' : '';
    final payload = args.length > 1 && args[1] != null ? '${args[1]}' : '';
    switch (name) {
      case 'SynObject' || 'ForAliPayText':
        await _handlePay(payload);
      case 'Common':
        await Clipboard.setData(ClipboardData(text: payload));
      case 'openPage' || 'openTitlePage':
        await _openBridgePage(payload);
      case 'giveAccount':
        // 卡号由页面的 giveAccount 告知，H5 自己持有，容器只负责不打断。
        _account = payload.isEmpty ? null : payload;
        break;
      case 'CaptureResult':
        final completer = _capture;
        _capture = null;
        if (completer != null && !completer.isCompleted) {
          try {
            final decoded = jsonDecode(payload);
            completer.complete(
              decoded is Map<String, dynamic> ? decoded : null,
            );
          } catch (_) {
            completer.complete(null);
          }
        }
      default:
        break;
    }
    return null;
  }

  Future<void> _handlePay(String payload) async {
    final instruction = parseCardPayInstruction(payload);
    if (instruction == null) {
      if (mounted) AppToast.show(context, '支付指令无法解析');
      return;
    }
    final result = await ref.read(cardPayLauncherProvider)(payload);
    if (!mounted || !_current) return;
    AppToast.show(context, switch (result) {
      CardPayLaunchResult.cashier => '已打开支付宝收银台',
      CardPayLaunchResult.app => '已唤起支付宝',
      CardPayLaunchResult.unsupported => '该支付通道未接入，请在官方客户端完成',
      CardPayLaunchResult.failed => '没能唤起支付宝，请检查是否已安装',
    });
  }

  Future<void> _openBridgePage(String payload) async {
    final plaintext = decryptCardBridgePayload(payload);
    if (plaintext == null) return;
    // 原生格式：url||isPost||showTitle||titleColor，解密后按 "★" 拆段。
    final target = campusCardResolvePage(plaintext.split('★').first);
    if (target.host != _entry.host) {
      await _openExternal(target);
      return;
    }
    await _controller?.loadUrl(urlRequest: URLRequest(url: WebUri('$target')));
  }

  /// 账户页/电费页把余额写在页面文字里，接口字段还没抓到（见 07-alipay-jump.md），
  /// 先读可见文本供生活服务卡片；读不到保持原值，不拿 0 或旧值冒充当前余额。
  Future<void> _absorbVisibleText() async {
    if (!_current) return;
    try {
      final text = await _controller?.evaluateJavascript(
        source: 'document.body ? document.body.innerText : ""',
      );
      if (text is String && text.isNotEmpty && _current) {
        ref.read(lifeServiceSnapshotProvider.notifier).absorbPage(text);
      }
    } catch (_) {}
  }

  /// 开发模式采集：当前页面文本 + 四个只读接口 + 中央配置，写一份 JSON 到本地。
  /// 只读，不下单、不改密、不挂失；会话凭据不落盘。
  Future<void> _captureCurrentPage() async {
    if (_capturing) return;
    final token = _token;
    if (token == null || token.isEmpty) {
      AppToast.show(context, '先在 H5 里登录小灵龙，再点采集');
      return;
    }
    setState(() => _capturing = true);
    try {
      final completer = Completer<Map<String, dynamic>?>();
      _capture = completer;
      await _controller?.evaluateJavascript(
        source: _captureScript(token: token, sno: _sno, account: _account),
      );
      final page = await completer.future.timeout(
        const Duration(seconds: 45),
        onTimeout: () => null,
      );
      final capture = <String, dynamic>{
        'kind': 'xiaolinglong-card',
        'capturedAt': DateTime.now().toIso8601String(),
        'entry': '$_entry',
        'session': {
          'token': token.isEmpty ? null : '(redacted)',
          'sno': _sno == null || _sno!.isEmpty ? null : '(redacted)',
        },
        'page': page,
        'central': await captureCentralConfig(),
      };
      final path = await saveCardCapture(capture);
      if (!mounted) return;
      await Clipboard.setData(ClipboardData(text: path));
      if (mounted) AppToast.show(context, '已保存并复制路径：$path');
    } catch (error) {
      if (mounted) AppToast.show(context, '采集失败：$error');
    } finally {
      if (mounted) setState(() => _capturing = false);
    }
  }

  /// 页面内异步采集：同源 fetch 自带 cookie，比把 cookie 搬进 dio 更稳。
  String _captureScript({required String token, String? sno, String? account}) {
    final ticket = jsonEncode(token);
    final snoArg = jsonEncode(sno ?? '');
    final accountArg = jsonEncode(account ?? '');
    return '''
(async function () {
  var out = {url: location.href, collectedAt: new Date().toISOString(), endpoints: {}};
  try {
    var meta = {versionName: '1.4.7', versionCode: '10407', clientType: '1'};
    var ticket = $ticket;
    async function post(path, params) {
      var body = new URLSearchParams(Object.assign({}, meta, params));
      var response = await fetch(path, {
        method: 'POST',
        credentials: 'include',
        headers: {'Content-Type': 'application/x-www-form-urlencoded', 'app-ticket': ticket},
        body: body
      });
      return {status: response.status, body: (await response.text()).slice(0, 200000)};
    }
    out.pageText = ((document.body && document.body.innerText) || '').slice(0, 200000);
    out.endpoints.infoByToken = await post('/NoBase/GetInfoByToken', {token: ticket});
    var sno = $snoArg;
    var account = $accountArg;
    if (sno) {
      out.endpoints.accountList = await post('/NoBase/GetAccountListBySno', {sno: sno});
      out.endpoints.believeInfo = await post('/NoBase/GetBelieveInfoBySno', {sno: sno});
    }
    if (account) {
      out.endpoints.cardStatus = await post('/NoBase/GetCardStatusByAccount', {account: account});
    }
  } catch (error) {
    out.error = String(error);
  }
  window.flutter_inappwebview.callHandler('cardBridge', 'CaptureResult', JSON.stringify(out));
})();
''';
  }

  /// 登录成功时 H5 会跳到 `synjones2m?json=<用户 JSON>`，原生在这里接管并进入大厅。
  Future<NavigationActionPolicy> _override(NavigationAction action) async {
    final uri = Uri.tryParse(action.request.url?.toString() ?? '');
    if (uri == null) return NavigationActionPolicy.ALLOW;
    if (uri.scheme == 'synjones2m') {
      final json = uri.queryParameters['json'];
      if (json != null && json.isNotEmpty) {
        try {
          final user = jsonDecode(json);
          final token = user is Map ? '${user['token'] ?? ''}' : '';
          if (token.isNotEmpty) {
            _token = token;
            _sno = user is Map ? '${user['user_sno'] ?? ''}' : null;
            _account = user is Map ? '${user['user_account'] ?? ''}' : null;
            await _controller?.loadUrl(
              urlRequest: URLRequest(
                url: WebUri('${campusCardServiceUri(token: token)}'),
              ),
            );
            if (widget.captureAfterLogin) {
              unawaited(_captureCurrentPage());
            }
            return NavigationActionPolicy.CANCEL;
          }
        } catch (_) {}
      }
      await _controller?.loadUrl(
        urlRequest: URLRequest(url: WebUri('${campusCardLoginUri()}')),
      );
      return NavigationActionPolicy.CANCEL;
    }
    if (const {'http', 'https'}.contains(uri.scheme)) {
      return NavigationActionPolicy.ALLOW;
    }
    if (const {'alipays', 'weixin', 'mailto', 'tel'}.contains(uri.scheme)) {
      await _openExternal(uri);
    }
    return NavigationActionPolicy.CANCEL;
  }

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    ref.listen(browserIdentityProvider, (_, next) {
      if (next == _identity) return;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final route = ModalRoute.of(context);
        if (route != null && route.isActive) {
          Navigator.of(context).removeRoute(route);
        }
      });
    });
    return CampusWebFrame(
      title: '校园卡',
      onBack: () => Navigator.of(context).pop(),
      child: Stack(
        children: [
          if (_ready)
            InAppWebView(
              webViewEnvironment: _environment,
              initialUrlRequest: URLRequest(url: WebUri('$_entry')),
              initialSettings: InAppWebViewSettings(
                javaScriptEnabled: true,
                domStorageEnabled: true,
                databaseEnabled: true,
                thirdPartyCookiesEnabled: true,
                sharedCookiesEnabled: true,
                useShouldOverrideUrlLoading: true,
                supportMultipleWindows: true,
                javaScriptCanOpenWindowsAutomatically: false,
                isInspectable: false,
              ),
              initialUserScripts: UnmodifiableListView<UserScript>([
                UserScript(
                  source: _cardBridgeShim,
                  injectionTime: UserScriptInjectionTime.AT_DOCUMENT_START,
                ),
              ]),
              onWebViewCreated: (controller) {
                _controller = controller;
                controller.addJavaScriptHandler(
                  handlerName: 'cardBridge',
                  callback: _onBridge,
                );
              },
              onProgressChanged: (_, value) {
                if (_current) setState(() => _progress = value / 100);
              },
              onLoadStart: (_, _) {
                if (_current) {
                  setState(() {
                    _progress = 0;
                    _error = null;
                  });
                }
              },
              onLoadStop: (_, uri) {
                if (_current) setState(() => _progress = 1);
                unawaited(_absorbVisibleText());
              },
              onReceivedError: (_, request, error) {
                if (_current &&
                    request.isForMainFrame == true &&
                    !error.description.contains('ERR_ABORTED')) {
                  setState(
                    () => _error =
                        '校园卡页面打不开：小灵龙只放行校园网，'
                        '请连校园 Wi-Fi 或先登录学校 WebVPN',
                  );
                  ref
                      .read(lifeServiceSnapshotProvider.notifier)
                      .markAttempt(LifeUpdateIssue.unreachable);
                }
              },
              shouldOverrideUrlLoading: (_, action) => _override(action),
              onCreateWindow: (controller, action) async {
                final uri = Uri.tryParse(action.request.url?.toString() ?? '');
                if (_current && uri != null && uri.host == _entry.host) {
                  await controller.loadUrl(
                    urlRequest: URLRequest(url: WebUri('$uri')),
                  );
                }
                return false;
              },
            ),
          if (!_ready && _error == null)
            const Center(child: CircularProgressIndicator()),
          if (_ready && _progress < 1 && _error == null)
            Align(
              alignment: Alignment.topCenter,
              child: LinearProgressIndicator(
                value: _progress == 0 ? null : _progress,
                minHeight: 2,
              ),
            ),
          if (_error != null)
            Positioned.fill(
              child: ColoredBox(
                color: p.canvas,
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(_error!, textAlign: TextAlign.center),
                        const SizedBox(height: 16),
                        Wrap(
                          spacing: 12,
                          runSpacing: 8,
                          children: [
                            AppButton(
                              label: '重试',
                              onPressed: () {
                                setState(() => _error = null);
                                if (_ready) {
                                  unawaited(_controller?.reload());
                                } else {
                                  unawaited(_prepare());
                                }
                              },
                            ),
                            AppButton(
                              kind: AppButtonKind.secondary,
                              label: '系统浏览器打开',
                              onPressed: () => _openExternal(_entry),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
