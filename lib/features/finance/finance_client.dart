import 'package:cookie_jar/cookie_jar.dart';
import 'package:dio/dio.dart';
import 'package:dio_cookie_manager/dio_cookie_manager.dart';
import 'package:xmu_rollcall/core/network/rate_limiter.dart';
import 'package:xmu_rollcall/core/network/tron_endpoints.dart';
import 'package:xmu_rollcall/features/auth/ids_auth.dart';
import 'finance_models.dart';
export 'finance_models.dart';

const _allowedFinanceHosts = {'cwcxsjf.xmu.edu.cn', 'ids.xmu.edu.cn'};

final _jsRedirectPattern = RegExp(
  r'''window\.location(?:\.href)?\s*=\s*['"]([^'"]+)['"]''',
  caseSensitive: false,
);

final _scriptOrStylePattern = RegExp(
  r'<(script|style)\b[^>]*>[\s\S]*?</\1>',
  caseSensitive: false,
);
final _brPattern = RegExp(r'<br\s*/?>', caseSensitive: false);
final _tagPattern = RegExp(r'<[^>]+>');
final _whitespacePattern = RegExp(r'\s+');
final _trPattern = RegExp(r'<tr\b[^>]*>([\s\S]*?)</tr>', caseSensitive: false);
final _cellPattern = RegExp(
  r'<(t[dh])\b[^>]*>([\s\S]*?)</\1>',
  caseSensitive: false,
);
final _billViewHrefPattern = RegExp(
  r'''(?:href\s*=\s*['"]|window\.open\s*\(\s*['"])([^'"]*BillView\.aspx[^'"]*)['"]''',
  caseSensitive: false,
);
final _billViewRawPattern = RegExp(
  r'((?:\.\./|/wsyh/|https?://cwcxsjf\.xmu\.edu\.cn/wsyh/)?BillView\.aspx\?pid=[A-Za-z0-9_\-%&=]+)',
  caseSensitive: false,
);
final _numericEntityPattern = RegExp(r'&#(\d+);');
final _hexEntityPattern = RegExp(r'&#x([0-9a-fA-F]+);');

String _decodeHtmlEntities(String text) {
  var result = text
      .replaceAll('&nbsp;', ' ')
      .replaceAll('&amp;', '&')
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll('&#39;', "'")
      .replaceAll('&apos;', "'")
      .replaceAll('&yen;', '¥')
      .replaceAll('&#165;', '¥');
  result = result.replaceAllMapped(_numericEntityPattern, (m) {
    final code = int.tryParse(m[1] ?? '');
    if (code == null || code <= 0 || code > 0x10FFFF) return m[0]!;
    return String.fromCharCode(code);
  });
  result = result.replaceAllMapped(_hexEntityPattern, (m) {
    final code = int.tryParse(m[1] ?? '', radix: 16);
    if (code == null || code <= 0 || code > 0x10FFFF) return m[0]!;
    return String.fromCharCode(code);
  });
  return result;
}

String _stripHtml(String raw) {
  final withoutScripts = raw.replaceAll(_scriptOrStylePattern, ' ');
  final withBreaks = withoutScripts.replaceAll(_brPattern, ' ');
  final withoutTags = withBreaks.replaceAll(_tagPattern, ' ');
  final decoded = _decodeHtmlEntities(withoutTags);
  return decoded.replaceAll(_whitespacePattern, ' ').trim();
}

/// Extracts the full `<table ... id="$tableId">...</table>` block, handling
/// nested tables by tracking open/close depth.
String? _extractTableById(String html, String tableId) {
  final openPattern = RegExp(
    '<table\\b[^>]*\\bid\\s*=\\s*(?:"$tableId"|\'$tableId\'|$tableId\\b)[^>]*>',
    caseSensitive: false,
  );
  final startMatch = openPattern.firstMatch(html);
  if (startMatch == null) return null;

  final tokenPattern = RegExp(r'</?table\b[^>]*>', caseSensitive: false);
  var depth = 0;
  for (final match in tokenPattern.allMatches(html, startMatch.start)) {
    final token = match.group(0)!.toLowerCase();
    if (token.startsWith('</table')) {
      depth--;
      if (depth <= 0) {
        return html.substring(startMatch.start, match.end);
      }
    } else {
      depth++;
    }
  }
  return html.substring(startMatch.start);
}

class _ParsedTableRow {
  const _ParsedTableRow({
    required this.rawHtml,
    required this.cells,
    required this.hasHeaderCells,
  });

  final String rawHtml;
  final List<String> cells;
  final bool hasHeaderCells;
}

List<_ParsedTableRow> _extractRows(String tableHtml) {
  final rows = <_ParsedTableRow>[];
  for (final trMatch in _trPattern.allMatches(tableHtml)) {
    final rowHtml = trMatch.group(1) ?? '';
    final cells = <String>[];
    var hasTh = false;
    for (final cellMatch in _cellPattern.allMatches(rowHtml)) {
      if ((cellMatch.group(1) ?? '').toLowerCase() == 'th') {
        hasTh = true;
      }
      cells.add(_stripHtml(cellMatch.group(2) ?? ''));
    }
    if (cells.isNotEmpty) {
      rows.add(
        _ParsedTableRow(
          rawHtml: rowHtml,
          cells: cells,
          hasHeaderCells: hasTh,
        ),
      );
    }
  }
  return rows;
}

bool _isEmptyPlaceholderRow(List<String> cells) {
  if (cells.isEmpty) return true;
  if (cells.every((c) => c.isEmpty)) return true;
  if (cells.first == '总共' ||
      cells.contains('条记录') ||
      cells.contains('最首页') ||
      cells.contains('前一页')) {
    return true;
  }
  if (cells.length == 1) {
    final text = cells.first;
    if (text.contains('暂无') ||
        text.contains('没有欠费') ||
        text.contains('无记录') ||
        text.contains('无数据') ||
        text.contains('总共')) {
      return true;
    }
  }
  return false;
}

String? _extractBillViewUrl(String rowHtml, Uri baseUri) {
  final match =
      _billViewHrefPattern.firstMatch(rowHtml) ??
      _billViewRawPattern.firstMatch(rowHtml);
  final rawTarget = match?.group(1);
  if (rawTarget == null || rawTarget.trim().isEmpty) return null;
  final decoded = _decodeHtmlEntities(rawTarget.trim());
  final resolved = baseUri.resolve(decoded);
  if (resolved.host != FinanceClient.origin.host) return null;
  return _normalizeAllowedFinanceUri(resolved).toString();
}

Uri _normalizeAllowedFinanceUri(Uri uri) {
  if (!_allowedFinanceHosts.contains(uri.host)) {
    throw const FormatException('财务缴费登录地址异常');
  }
  if (uri.scheme == 'https') return uri;
  if (uri.scheme == 'http') {
    return Uri(
      scheme: 'https',
      userInfo: uri.userInfo.isEmpty ? null : uri.userInfo,
      host: uri.host,
      port: uri.hasPort && uri.port != 80 ? uri.port : null,
      path: uri.path,
      query: uri.hasQuery ? uri.query : null,
      fragment: uri.hasFragment ? uri.fragment : null,
    );
  }
  throw const FormatException('财务缴费登录地址异常');
}

/// Parses `Modules/xmcx/xmcx.aspx` (`table#table_xm`) into [FinanceFeeItem]s.
List<FinanceFeeItem> parseFinanceCurrentFeesHtml(String html) {
  final table = _extractTableById(html, 'table_xm');
  if (table == null) return const [];
  final items = <FinanceFeeItem>[];
  for (final row in _extractRows(table)) {
    if (row.hasHeaderCells || _isEmptyPlaceholderRow(row.cells)) continue;
    if (row.cells.length < 10) continue;
    if (row.cells[0] == '收费期间' && row.cells[1] == '收费项目') continue;
    final name = row.cells[1];
    final period = row.cells[0];
    if (name.isEmpty && period.isEmpty) continue;
    items.add(
      FinanceFeeItem(
        period: period,
        name: name,
        startDate: row.cells[2],
        endDate: row.cells[3],
        feeStatus: row.cells[4],
        feeType: row.cells[5],
        payableAmount: parseFinanceAmount(row.cells[6]),
        paidAmount: parseFinanceAmount(row.cells[7]),
        arrearsAmount: parseFinanceAmount(row.cells[8]),
        payStatus: row.cells[9],
      ),
    );
  }
  return items;
}

/// Parses `Modules/xmcx/jfxx.aspx` (`table#Table1`) into [FinanceReceiptRecord]s.
List<FinanceReceiptRecord> parseFinanceReceiptsHtml(
  String html, {
  Uri? baseUri,
}) {
  final table = _extractTableById(html, 'Table1');
  if (table == null) return const [];
  final effectiveBase = baseUri ?? FinanceClient.receiptsUrl;
  final records = <FinanceReceiptRecord>[];
  for (final row in _extractRows(table)) {
    if (row.hasHeaderCells || _isEmptyPlaceholderRow(row.cells)) continue;
    if (row.cells.length < 4) continue;
    if (row.cells[0] == '收费单号' && row.cells[1] == '收费日期') continue;
    final billNo = row.cells[0];
    final payDate = row.cells[1];
    if (billNo.isEmpty && payDate.isEmpty) continue;
    records.add(
      FinanceReceiptRecord(
        billNo: billNo,
        payDate: payDate,
        creator: row.cells[2],
        electronicReceipt: row.cells[3],
        receiptUrl: _extractBillViewUrl(row.rawHtml, effectiveBase),
        note: row.cells.length > 5 ? row.cells[5] : '',
      ),
    );
  }
  return records;
}

/// Parses `Modules/ddcx/jyjl.aspx?type=0` (`table#table`) into [FinanceBankOrder]s.
List<FinanceBankOrder> parseFinanceOrdersHtml(String html) {
  final table = _extractTableById(html, 'table');
  if (table == null) return const [];
  final orders = <FinanceBankOrder>[];
  for (final row in _extractRows(table)) {
    if (row.hasHeaderCells || _isEmptyPlaceholderRow(row.cells)) continue;
    if (row.cells.length < 8) continue;
    if (row.cells[0] == '银行订单' && row.cells[1] == '订单日期') continue;
    final orderNo = row.cells[0];
    if (orderNo.isEmpty) continue;
    final statusText = row.cells[7];
    final normalizedStatus = statusText.toLowerCase();
    final success =
        statusText.contains('成功') ||
        statusText.contains('已支付') ||
        statusText == '是' ||
        normalizedStatus == 'true' ||
        normalizedStatus == 'success';
    orders.add(
      FinanceBankOrder(
        orderNo: orderNo,
        orderDate: row.cells[1],
        orderTime: row.cells[2],
        bankName: row.cells[3],
        orderAmount: parseFinanceAmount(row.cells[4]),
        feeAmount: parseFinanceAmount(row.cells[5]),
        tradeAmount: parseFinanceAmount(row.cells[6]),
        paySuccess: success,
        payStatusText: statusText,
      ),
    );
  }
  return orders;
}

/// Read-only HTTP client for `cwcxsjf.xmu.edu.cn/wsyh/` via IDS CAS login.
class FinanceClient {
  FinanceClient({Dio? dio, RateLimiter? limiter})
    : dio = dio ?? Dio(),
      limiter =
          limiter ??
          RateLimiter(minInterval: const Duration(milliseconds: 150)) {
    this.dio.interceptors.add(CookieManager(jar));
    this.dio.options.connectTimeout = const Duration(seconds: 20);
    this.dio.options.receiveTimeout = const Duration(seconds: 30);
  }

  static final origin = Uri.parse('https://cwcxsjf.xmu.edu.cn');
  static final portalUrl = Uri.parse('https://cwcxsjf.xmu.edu.cn/wsyh/');
  static final casLoginUrl = Uri.parse(
    'https://cwcxsjf.xmu.edu.cn/wsyh/CasLogin.aspx',
  );
  static final mainUrl = Uri.parse('https://cwcxsjf.xmu.edu.cn/wsyh/main.aspx');
  static final currentFeesUrl = Uri.parse(
    'https://cwcxsjf.xmu.edu.cn/wsyh/Modules/xmcx/xmcx.aspx',
  );
  static final receiptsUrl = Uri.parse(
    'https://cwcxsjf.xmu.edu.cn/wsyh/Modules/xmcx/jfxx.aspx',
  );
  static final bankOrdersUrl = Uri.parse(
    'https://cwcxsjf.xmu.edu.cn/wsyh/Modules/ddcx/jyjl.aspx?type=0',
  );

  final Dio dio;
  final RateLimiter limiter;
  final jar = CookieJar();
  Future<bool> Function()? identityGuard;

  String? _username;
  bool _connected = false;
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
  }) async {
    final normalized = _normalizeAllowedFinanceUri(uri);
    final result = await limiter.schedule(() async {
      await _guard();
      return dio.requestUri<dynamic>(
        normalized,
        data: data,
        options: Options(
          method: method,
          contentType: contentType,
          responseType: ResponseType.plain,
          followRedirects: false,
          validateStatus: (s) => s != null && s < 500,
          headers: {'User-Agent': TronEndpoints.userAgent},
        ),
      );
    });
    await _guard();
    return result;
  }

  bool _looksLikeLoginBounce(Uri uri, Response<dynamic> response, String html) {
    if (uri.host == 'ids.xmu.edu.cn') return true;
    final status = response.statusCode ?? 0;
    if ({301, 302, 303, 307, 308}.contains(status)) {
      final location = response.headers.value('location') ?? '';
      if (location.contains('ids.xmu.edu.cn') ||
          location.toLowerCase().contains('caslogin.aspx') ||
          location.toLowerCase().contains('login.aspx')) {
        return true;
      }
    }
    if (html.contains('pwdEncryptSalt')) return true;
    final jsMatch = _jsRedirectPattern.firstMatch(html);
    if (jsMatch != null) {
      final target = (jsMatch.group(1) ?? '').toLowerCase();
      if (target.contains('ids.xmu.edu.cn') ||
          target.contains('caslogin.aspx') ||
          target.contains('login.aspx')) {
        return true;
      }
    }
    return false;
  }

  Future<void> connect({
    required String username,
    String? password,
    CookieJar? sso,
  }) {
    if (_username != null && _username != username) {
      throw const FormatException('财务缴费会话与所选账号不一致');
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
    if (_connected) return;
    final ids = Uri.parse('https://ids.xmu.edu.cn/authserver/login');
    if (sso != null) {
      await jar.saveFromResponse(ids, await sso.loadForRequest(ids));
    }

    var uri = casLoginUrl;
    var submitted = false;
    var verifiedMain = false;

    for (var i = 0; i < 16; i++) {
      uri = _normalizeAllowedFinanceUri(uri);
      final response = await _hop('GET', uri);
      final html = '${response.data ?? ''}';

      if (uri.host == ids.host && html.contains('pwdEncryptSalt')) {
        if (submitted || password == null) {
          throw const FormatException('请重新登录所选账号以连接财务缴费平台');
        }
        submitted = true;
        final next = await IdsAuth(
          _hop,
        ).submit(url: uri, html: html, username: username, password: password);
        uri = _normalizeAllowedFinanceUri(next);
        continue;
      }

      final location = response.headers.value('location');
      if (location != null &&
          {301, 302, 303, 307, 308}.contains(response.statusCode)) {
        uri = _normalizeAllowedFinanceUri(uri.resolve(location));
        continue;
      }

      if (uri.host == origin.host && response.statusCode == 200) {
        final jsMatch = _jsRedirectPattern.firstMatch(html);
        if (jsMatch != null) {
          final target = jsMatch.group(1)?.trim();
          if (target != null && target.isNotEmpty) {
            uri = _normalizeAllowedFinanceUri(uri.resolve(target));
            continue;
          }
        }

        final lowerPath = uri.path.toLowerCase();
        final isLoggedInLanding =
            lowerPath.endsWith('/main.aspx') ||
            lowerPath.endsWith('/aapppage/index.aspx');
        if (isLoggedInLanding && !_looksLikeLoginBounce(uri, response, html)) {
          _connected = true;
          _username = username;
          return;
        }

        if (!verifiedMain) {
          verifiedMain = true;
          uri = mainUrl;
          continue;
        }
      }

      throw const FormatException('财务缴费平台登录未完成，请更新后重试');
    }
    throw const FormatException('财务缴费平台登录跳转过多');
  }

  Future<String> _fetchReadOnlyPage(Uri uri) async {
    final response = await _hop('GET', uri);
    final html = '${response.data ?? ''}';
    if (_looksLikeLoginBounce(uri, response, html)) {
      _connected = false;
      throw const FormatException('财务缴费会话已过期，请刷新重试');
    }
    if (response.statusCode != 200) {
      throw const FormatException('财务缴费页面暂时不可用');
    }
    return html;
  }

  /// Fetches current fees, paid receipts, and bank orders serially with
  /// partial failure tolerance. Strictly read-only (never submits payments).
  Future<FinanceSnapshot> fetchSnapshot() async {
    if (!_connected) {
      throw const FormatException('尚未连接财务缴费平台');
    }

    var currentFees = const <FinanceFeeItem>[];
    var receipts = const <FinanceReceiptRecord>[];
    var bankOrders = const <FinanceBankOrder>[];
    final warnings = <String>[];
    var successes = 0;
    Object? lastError;

    try {
      final html = await _fetchReadOnlyPage(currentFeesUrl);
      currentFees = parseFinanceCurrentFeesHtml(html);
      successes++;
    } on StateError {
      rethrow;
    } catch (error) {
      lastError = error;
      warnings.add('待缴费用读取失败');
    }

    try {
      final html = await _fetchReadOnlyPage(receiptsUrl);
      receipts = parseFinanceReceiptsHtml(html, baseUri: receiptsUrl);
      successes++;
    } on StateError {
      rethrow;
    } catch (error) {
      lastError = error;
      warnings.add('已缴记录读取失败');
    }

    try {
      final html = await _fetchReadOnlyPage(bankOrdersUrl);
      bankOrders = parseFinanceOrdersHtml(html);
      successes++;
    } on StateError {
      rethrow;
    } catch (error) {
      lastError = error;
      warnings.add('交易流水读取失败');
    }

    if (successes == 0) {
      if (lastError is FormatException) throw lastError;
      throw const FormatException('财务缴费信息读取失败，请稍后重试');
    }

    return FinanceSnapshot(
      currentFees: currentFees,
      receipts: receipts,
      bankOrders: bankOrders,
      partialWarnings: warnings,
      fetchedAt: DateTime.now(),
    );
  }

  void close() {
    _connected = false;
    dio.close();
  }
}
