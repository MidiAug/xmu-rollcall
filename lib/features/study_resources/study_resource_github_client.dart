import 'dart:convert';

import 'package:dio/dio.dart';

import 'study_resource_models.dart';

/// Lightweight GitHub REST API client for repository metadata, tree browsing,
/// and small README text previews. Uses ETag conditional requests to conserve
/// anonymous quota and never sends any campus credentials.
class StudyResourceGithubClient {
  StudyResourceGithubClient({
    Dio? dio,
    DateTime Function()? now,
    this.tokenProvider,
  }) : _dio =
           dio ??
           Dio(
             BaseOptions(
               connectTimeout: const Duration(seconds: 10),
               receiveTimeout: const Duration(seconds: 12),
               headers: const <String, String>{
                 'Accept': 'application/vnd.github+json',
                 'X-GitHub-Api-Version': '2022-11-28',
               },
               validateStatus: (status) => status != null && status < 500,
             ),
           ),
       _now = now ?? DateTime.now;

  static const int maxReadmeBytes = 200 * 1024;

  final Dio _dio;
  final DateTime Function() _now;
  final String? Function()? tokenProvider;

  /// Only attaches Bearer token to direct `api.github.com` requests — never to
  /// third-party acceleration mirrors.
  Map<String, String> _apiHeaders({String? etag}) {
    final token = tokenProvider?.call()?.trim();
    return <String, String>{
      if (etag != null && etag.isNotEmpty) 'If-None-Match': etag,
      if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
    };
  }

  /// Fetches live star count, default branch, and last push date.
  /// Returns `null` when ETag matches (`304 Not Modified`).
  Future<StudyRepoMeta?> fetchRepoMeta(
    String owner,
    String repo, {
    String? etag,
  }) async {
    final response = await _dio.get<dynamic>(
      'https://api.github.com/repos/$owner/$repo',
      options: Options(headers: _apiHeaders(etag: etag)),
    );
    _checkRateLimit(response);
    if (response.statusCode == 304) return null;
    if (response.statusCode != 200) {
      throw DioException(
        requestOptions: response.requestOptions,
        response: response,
        message: 'GitHub API 返回 ${response.statusCode}',
      );
    }
    final data = _asMap(response.data);
    if (data == null) {
      throw const FormatException('无法解析仓库元数据');
    }
    return StudyRepoMeta(
      stars: (data['stargazers_count'] as num?)?.toInt() ?? 0,
      pushedAt: DateTime.tryParse(data['pushed_at'] as String? ?? ''),
      defaultBranch: data['default_branch'] as String?,
      etag: response.headers.value('etag'),
      fetchedAt: _now(),
    );
  }

  /// Fetches entries inside [path] (empty string for repo root).
  /// Returns `null` when ETag matches (`304 Not Modified`).
  Future<StudyDirectoryListing?> fetchDirectory(
    String owner,
    String repo, {
    String path = '',
    String? branch,
    String? etag,
  }) async {
    final cleanPath = path.trim().replaceAll(RegExp(r'^/+|/+$'), '');
    final encodedPath = cleanPath.isEmpty
        ? ''
        : '/${cleanPath.split('/').map(Uri.encodeComponent).join('/')}';
    final query = <String, dynamic>{
      if (branch != null && branch.isNotEmpty) 'ref': branch,
    };
    final response = await _dio.get<dynamic>(
      'https://api.github.com/repos/$owner/$repo/contents$encodedPath',
      queryParameters: query.isEmpty ? null : query,
      options: Options(headers: _apiHeaders(etag: etag)),
    );
    _checkRateLimit(response);
    if (response.statusCode == 304) return null;
    if (response.statusCode != 200) {
      throw DioException(
        requestOptions: response.requestOptions,
        response: response,
        message: '目录读取失败（HTTP ${response.statusCode}）',
      );
    }
    final raw = response.data is String
        ? jsonDecode(response.data as String)
        : response.data;
    if (raw is! List) {
      throw const FormatException('返回内容不是目录列表');
    }
    final entries = <StudyRepoEntry>[];
    for (final item in raw) {
      if (item is! Map) continue;
      final map = Map<String, dynamic>.from(item);
      final name = map['name'] as String? ?? '';
      final itemPath = map['path'] as String? ?? '';
      final type = map['type'] as String? ?? '';
      if (name.isEmpty || itemPath.isEmpty) continue;
      entries.add(
        StudyRepoEntry(
          name: name,
          path: itemPath,
          isDirectory: type == 'dir',
          sizeBytes: (map['size'] as num?)?.toInt() ?? 0,
          downloadUrl: map['download_url'] as String?,
          htmlUrl: map['html_url'] as String?,
        ),
      );
    }
    entries.sort((a, b) {
      if (a.isDirectory != b.isDirectory) return a.isDirectory ? -1 : 1;
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
    return StudyDirectoryListing(
      entries: entries,
      etag: response.headers.value('etag'),
      fetchedAt: _now(),
    );
  }

  /// Fetches a small text/Markdown file (e.g. README.md) using the user's
  /// mirror preference first, falling back to direct raw URL if needed.
  Future<String> fetchTextPreview(
    String rawDownloadUrl, {
    required StudyResourcePrefs prefs,
  }) async {
    final primary = prefs.resolveDownloadUrl(rawDownloadUrl);
    final candidates = <Uri>[
      primary,
      if (primary.toString() != rawDownloadUrl) Uri.parse(rawDownloadUrl),
    ];
    Object? lastError;
    for (final uri in candidates) {
      try {
        final response = await _dio.get<String>(
          uri.toString(),
          options: Options(responseType: ResponseType.plain),
        );
        if (response.statusCode == 200 && response.data != null) {
          final text = response.data!;
          if (text.length > maxReadmeBytes) {
            return '${text.substring(0, maxReadmeBytes)}\n\n（文件较大，仅展示前 200KB 内容）';
          }
          return text;
        }
        lastError = StateError('HTTP ${response.statusCode}');
      } catch (e) {
        lastError = e;
      }
    }
    throw lastError ?? StateError('无法加载说明文档');
  }

  void _checkRateLimit(Response<dynamic> response) {
    final status = response.statusCode ?? 0;
    final remaining = response.headers.value('x-ratelimit-remaining');
    if (status == 429 || (status == 403 && remaining == '0')) {
      final resetRaw = int.tryParse(
        response.headers.value('x-ratelimit-reset') ?? '',
      );
      final resetAt = resetRaw == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(resetRaw * 1000);
      throw StudyRateLimitException(resetAt: resetAt);
    }
  }

  Map<String, dynamic>? _asMap(dynamic data) {
    if (data is Map) return Map<String, dynamic>.from(data);
    if (data is String && data.isNotEmpty) {
      final decoded = jsonDecode(data);
      if (decoded is Map) return Map<String, dynamic>.from(decoded);
    }
    return null;
  }
}
