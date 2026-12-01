import 'package:dio/dio.dart';
import 'package:xmu_rollcall/core/text/html_plain_text.dart';

import 'notice_models.dart';

/// Fetches and parses public XMU notice list pages and article plain text.
///
/// Never executes or renders remote HTML/JS and never attaches login cookies.
class CampusNoticeClient {
  CampusNoticeClient({Dio? dio})
    : _dio =
          dio ??
          Dio(
            BaseOptions(
              connectTimeout: const Duration(seconds: 8),
              receiveTimeout: const Duration(seconds: 10),
              responseType: ResponseType.plain,
              followRedirects: true,
              headers: const <String, Object>{
                'User-Agent':
                    'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
                    '(KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36',
                'Accept':
                    'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8',
                'Accept-Language': 'zh-CN,zh;q=0.9,en;q=0.8',
              },
            ),
          );

  final Dio _dio;

  static final _scriptStyleCommentPattern = RegExp(
    r'<(script|style|noscript|iframe)\b[^>]*>.*?</\1>|<!--.*?-->',
    caseSensitive: false,
    dotAll: true,
  );
  static final _blockPattern = RegExp(
    r'<(li|tr)\b[^>]*>(.*?)</\1>',
    caseSensitive: false,
    dotAll: true,
  );
  static final _anchorPattern = RegExp(
    r'''<a\b([^>]*)>(.*?)</a>''',
    caseSensitive: false,
    dotAll: true,
  );
  static final _hrefPattern = RegExp(
    r'''href\s*=\s*(?:"([^"]+)"|'([^']+)'|([^\s>]+))''',
    caseSensitive: false,
  );
  static final _titleAttrPattern = RegExp(
    r'''title\s*=\s*(?:"([^"]+)"|'([^']+)')''',
    caseSensitive: false,
  );
  static final _datePattern = RegExp(
    r'(20\d{2})[-/.年](\d{1,2})[-/.月](\d{1,2})日?',
  );
  static final _articleContainers = <RegExp>[
    RegExp(
      r'''<div\b[^>]*(?:id\s*=\s*["']vsb_content[^"']*["']|class\s*=\s*["'][^"']*(?:v_news_content|wp_articlecontent|article[-_ ]?content|news[-_ ]?content|entry[-_ ]?content)[^"']*["'])[^>]*>(.*?)</div>\s*(?:</div>)?''',
      caseSensitive: false,
      dotAll: true,
    ),
    RegExp(
      r'<article\b[^>]*>(.*?)</article>',
      caseSensitive: false,
      dotAll: true,
    ),
    RegExp(r'<body\b[^>]*>(.*?)</body>', caseSensitive: false, dotAll: true),
  ];

  static const _ignoredTitles = <String>{
    '首页',
    '上一页',
    '下一页',
    '尾页',
    '末页',
    '更多',
    'more',
    '返回',
    '登录',
    '通知公告',
    '教务通知',
    '新闻动态',
    '学术动态',
  };

  /// Fetches and parses a notice list page for [source].
  Future<List<CampusNoticeItem>> fetchNoticeList(
    NoticeSource source, {
    int limit = 30,
  }) async {
    final response = await _dio.get<String>(
      source.listUrl,
      options: Options(responseType: ResponseType.plain),
    );
    final html = response.data ?? '';
    return parseNoticeListHtml(html, source, limit: limit);
  }

  /// Fetches a notice article URL and extracts safe plain text only.
  Future<String> fetchNoticeBody(Uri url) async {
    final response = await _dio.get<String>(
      url.toString(),
      options: Options(responseType: ResponseType.plain),
    );
    final html = response.data ?? '';
    return extractNoticeBodyText(html);
  }

  /// Parses common Chinese university CMS (Boda / Nanda-Star / table/list) HTML.
  static List<CampusNoticeItem> parseNoticeListHtml(
    String html,
    NoticeSource source, {
    int limit = 30,
  }) {
    if (html.trim().isEmpty) return const <CampusNoticeItem>[];
    final cleaned = html.replaceAll(_scriptStyleCommentPattern, ' ');
    final seenUrls = <String>{};
    final items = <CampusNoticeItem>[];

    void tryAdd({
      required String rawHref,
      required String rawTitle,
      required DateTime? date,
    }) {
      if (items.length >= limit) return;
      final url = resolveNoticeUrl(rawHref, source.baseUrl);
      if (url == null || seenUrls.contains(url)) return;
      final title = _normalizeTitle(rawTitle);
      if (!_isValidNoticeTitle(title)) return;
      if (date == null && !_looksLikeNoticeUrl(url)) return;

      seenUrls.add(url);
      final tags = extractNoticeTags(title);
      items.add(
        CampusNoticeItem(
          id: _stableNoticeId(source.id, url),
          sourceId: source.id,
          sourceTitle: source.title,
          title: title,
          url: url,
          publishedAt: date,
          tags: tags,
          suggestedAction: inferSuggestedAction(
            title: title,
            tags: tags,
            sourceId: source.id,
          ),
        ),
      );
    }

    // Pass 1: Extract from <li> and <tr> blocks where title + date co-occur.
    for (final match in _blockPattern.allMatches(cleaned)) {
      final block = match.group(2) ?? '';
      final date = _extractDate(block);
      final anchors = _anchorPattern.allMatches(block).toList();
      if (anchors.isEmpty) continue;

      // Pick the anchor with the richest title text inside this row.
      String? bestHref;
      String bestTitle = '';
      for (final anchor in anchors) {
        final attrs = anchor.group(1) ?? '';
        final href = _extractHref(attrs);
        if (href == null) continue;
        final title = _extractAnchorTitle(attrs, anchor.group(2) ?? '');
        if (title.length > bestTitle.length) {
          bestTitle = title;
          bestHref = href;
        }
      }
      if (bestHref != null) {
        tryAdd(rawHref: bestHref, rawTitle: bestTitle, date: date);
      }
    }

    // Pass 2: Fallback scan for div/span-based CMS templates without <li>/<tr>.
    if (items.length < 3) {
      for (final anchor in _anchorPattern.allMatches(cleaned)) {
        final attrs = anchor.group(1) ?? '';
        final href = _extractHref(attrs);
        if (href == null) continue;
        final title = _extractAnchorTitle(attrs, anchor.group(2) ?? '');
        final windowStart = (anchor.start - 80).clamp(0, cleaned.length);
        final windowEnd = (anchor.end + 160).clamp(0, cleaned.length);
        final surrounding = cleaned.substring(windowStart, windowEnd);
        final date = _extractDate(surrounding);
        tryAdd(rawHref: href, rawTitle: title, date: date);
      }
    }

    items.sort((a, b) {
      final da = a.publishedAt;
      final db = b.publishedAt;
      if (da != null && db != null) {
        final cmp = db.compareTo(da);
        if (cmp != 0) return cmp;
      } else if (da != null) {
        return -1;
      } else if (db != null) {
        return 1;
      }
      return a.title.compareTo(b.title);
    });
    return List<CampusNoticeItem>.unmodifiable(items);
  }

  /// Resolves relative links against [baseUrl] and upgrades XMU hosts to HTTPS.
  static String? resolveNoticeUrl(String rawHref, String baseUrl) {
    final trimmed = rawHref.trim().replaceAll('&amp;', '&');
    if (trimmed.isEmpty ||
        trimmed.startsWith('#') ||
        trimmed.toLowerCase().startsWith('javascript:') ||
        trimmed.toLowerCase().startsWith('mailto:') ||
        trimmed.toLowerCase().startsWith('tel:')) {
      return null;
    }
    final base = Uri.tryParse(baseUrl);
    if (base == null) return null;
    final resolved = base.resolve(trimmed);
    if (resolved.scheme != 'http' && resolved.scheme != 'https') {
      return null;
    }
    if (resolved.scheme == 'http' &&
        (resolved.host == 'xmu.edu.cn' ||
            resolved.host.endsWith('.xmu.edu.cn'))) {
      return resolved.replace(scheme: 'https').toString();
    }
    return resolved.toString();
  }

  /// Extracts readable plain text from an article HTML document without tags.
  static String extractNoticeBodyText(String html) {
    if (html.trim().isEmpty) return '';
    final stripped = html.replaceAll(_scriptStyleCommentPattern, '');
    String candidate = stripped;
    for (final pattern in _articleContainers) {
      final match = pattern.firstMatch(stripped);
      if (match != null) {
        final inner = match.group(1) ?? '';
        final text = _cleanBodyText(readableHtmlText(inner));
        if (text.length >= 20) {
          return text;
        }
        candidate = inner;
      }
    }
    return _cleanBodyText(readableHtmlText(candidate));
  }

  static String _cleanBodyText(String text) {
    final lines = text
        .split('\n')
        .map((line) => line.replaceAll(RegExp(r'[ \t\r\u00A0]+'), ' ').trim())
        .toList();
    final compact = <String>[];
    var emptyRun = 0;
    for (final line in lines) {
      if (line.isEmpty) {
        emptyRun++;
        if (emptyRun <= 1 && compact.isNotEmpty) {
          compact.add('');
        }
      } else {
        emptyRun = 0;
        compact.add(line);
      }
    }
    while (compact.isNotEmpty && compact.last.isEmpty) {
      compact.removeLast();
    }
    return compact.join('\n').trim();
  }

  static String? _extractHref(String attrs) {
    final match = _hrefPattern.firstMatch(attrs);
    if (match == null) return null;
    return match.group(1) ?? match.group(2) ?? match.group(3);
  }

  static String _extractAnchorTitle(String attrs, String innerHtml) {
    final attrMatch = _titleAttrPattern.firstMatch(attrs);
    final attrTitle = _normalizeTitle(
      readableHtmlText(attrMatch?.group(1) ?? attrMatch?.group(2) ?? ''),
    );
    final innerTitle = _normalizeTitle(readableHtmlText(innerHtml));
    // Prefer the title attribute when inner text is truncated with ellipsis.
    if (attrTitle.length >= innerTitle.length && attrTitle.isNotEmpty) {
      return attrTitle;
    }
    return innerTitle.isNotEmpty ? innerTitle : attrTitle;
  }

  static String _normalizeTitle(String raw) =>
      raw.replaceAll(RegExp(r'\s+'), ' ').trim();

  static bool _isValidNoticeTitle(String title) {
    if (title.length < 5) return false;
    final lower = title.toLowerCase();
    if (_ignoredTitles.contains(lower)) return false;
    return true;
  }

  static bool _looksLikeNoticeUrl(String url) {
    final lower = url.toLowerCase();
    return lower.contains('/info/') ||
        lower.contains('content') ||
        lower.contains('article') ||
        lower.contains('notice') ||
        lower.endsWith('.htm') ||
        lower.endsWith('.html');
  }

  static DateTime? _extractDate(String text) {
    final match = _datePattern.firstMatch(text);
    if (match == null) return null;
    final year = int.tryParse(match.group(1)!);
    final month = int.tryParse(match.group(2)!);
    final day = int.tryParse(match.group(3)!);
    if (year == null ||
        month == null ||
        day == null ||
        month < 1 ||
        month > 12 ||
        day < 1 ||
        day > 31) {
      return null;
    }
    return DateTime(year, month, day);
  }

  static String _stableNoticeId(String sourceId, String url) {
    var hash = 0x811c9dc5;
    for (final unit in url.codeUnits) {
      hash ^= unit;
      hash = (hash * 0x01000193) & 0xffffffff;
    }
    return '${sourceId}_${hash.toRadixString(16).padLeft(8, '0')}';
  }
}
