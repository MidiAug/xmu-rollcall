import 'package:flutter/foundation.dart';
import 'package:xmu_rollcall/app/app_service_symbol.dart';

/// Top-level categories for open-source study resources.
enum StudyResourceCategory {
  all('全部', AppServiceTone.primary),
  favorites('已收藏', AppServiceTone.amber),
  csAndSe('信息与软工', AppServiceTone.primary),
  campusGeneral('全校通识', AppServiceTone.teal),
  otherMajors('其他院系', AppServiceTone.indigo),
  templates('论文与模板', AppServiceTone.amber),
  crossUniversity('跨校精选', AppServiceTone.emerald);

  const StudyResourceCategory(this.label, this.tone);
  final String label;
  final AppServiceTone tone;
}

/// Mirror acceleration strategies for GitHub web pages and raw file downloads.
enum StudyMirrorMode {
  autoMirror('自动加速', '通过公共镜像加速打开与下载'),
  direct('GitHub 直连', '直接访问 github.com 原站'),
  custom('自定义镜像', '使用你配置的 HTTPS 加速前缀');

  const StudyMirrorMode(this.label, this.description);
  final String label;
  final String description;
}

/// Persisted user preferences for study resources (excluded from cache clear).
@immutable
class StudyResourcePrefs {
  const StudyResourcePrefs({
    this.favoriteIds = const <String>{},
    this.mirrorMode = StudyMirrorMode.autoMirror,
    this.customMirrorPrefix = '',
  });

  static const defaultRawMirrorPrefix = 'https://gh-proxy.com/';
  static const defaultWebMirrorPrefix = 'https://gh-proxy.com/';

  final Set<String> favoriteIds;
  final StudyMirrorMode mirrorMode;
  final String customMirrorPrefix;

  bool isFavorite(String id) => favoriteIds.contains(id);

  String? get normalizedCustomPrefix {
    final trimmed = customMirrorPrefix.trim();
    if (trimmed.isEmpty) return null;
    final uri = Uri.tryParse(trimmed);
    if (uri == null || !uri.hasScheme || uri.scheme.toLowerCase() != 'https') {
      return null;
    }
    return trimmed.endsWith('/') ? trimmed : '$trimmed/';
  }

  /// Resolves a GitHub repository or directory URL according to [mirrorMode].
  Uri resolveWebUrl(String rawGithubUrl) {
    final original = Uri.parse(rawGithubUrl);
    return switch (mirrorMode) {
      StudyMirrorMode.direct => original,
      StudyMirrorMode.autoMirror => Uri.parse(
        '$defaultWebMirrorPrefix$rawGithubUrl',
      ),
      StudyMirrorMode.custom =>
        normalizedCustomPrefix != null
            ? Uri.parse('${normalizedCustomPrefix!}$rawGithubUrl')
            : original,
    };
  }

  /// Resolves a raw file download URL according to [mirrorMode].
  Uri resolveDownloadUrl(String rawUrl) {
    final original = Uri.parse(rawUrl);
    return switch (mirrorMode) {
      StudyMirrorMode.direct => original,
      StudyMirrorMode.autoMirror => Uri.parse('$defaultRawMirrorPrefix$rawUrl'),
      StudyMirrorMode.custom =>
        normalizedCustomPrefix != null
            ? Uri.parse('${normalizedCustomPrefix!}$rawUrl')
            : original,
    };
  }

  StudyResourcePrefs copyWith({
    Set<String>? favoriteIds,
    StudyMirrorMode? mirrorMode,
    String? customMirrorPrefix,
  }) => StudyResourcePrefs(
    favoriteIds: favoriteIds ?? this.favoriteIds,
    mirrorMode: mirrorMode ?? this.mirrorMode,
    customMirrorPrefix: customMirrorPrefix ?? this.customMirrorPrefix,
  );
}

/// Static catalog entry describing a curated open-source study repository.
@immutable
class StudyResourceItem {
  const StudyResourceItem({
    required this.id,
    required this.title,
    required this.owner,
    required this.repo,
    required this.defaultBranch,
    required this.summary,
    required this.category,
    required this.departmentLabel,
    required this.contentTags,
    this.collegeKeywords = const <String>[],
    this.searchKeywords = '',
    this.fallbackStars,
    this.isCommunity = true,
  });

  final String id;
  final String title;
  final String owner;
  final String repo;
  final String defaultBranch;
  final String summary;
  final StudyResourceCategory category;
  final String departmentLabel;
  final List<String> contentTags;
  final List<String> collegeKeywords;
  final String searchKeywords;
  final int? fallbackStars;
  final bool isCommunity;

  String get fullName => '$owner/$repo';
  String get githubUrl => 'https://github.com/$owner/$repo';

  String get searchText => [
    title,
    fullName,
    departmentLabel,
    summary,
    ...contentTags,
    ...collegeKeywords,
    searchKeywords,
  ].join(' ');

  /// Matches against the signed-in student's cached college / major profile.
  bool matchesStudentProfile({String college = '', String major = ''}) {
    if (collegeKeywords.isEmpty) return false;
    final haystack = '$college $major'.toLowerCase();
    if (haystack.trim().isEmpty) return false;
    for (final keyword in collegeKeywords) {
      final token = keyword.trim().toLowerCase();
      if (token.isNotEmpty && haystack.contains(token)) return true;
    }
    return false;
  }
}

/// Cached GitHub repository metadata (stars, push time, ETag).
@immutable
class StudyRepoMeta {
  const StudyRepoMeta({
    required this.stars,
    required this.fetchedAt,
    this.pushedAt,
    this.defaultBranch,
    this.etag,
  });

  final int stars;
  final DateTime? pushedAt;
  final String? defaultBranch;
  final String? etag;
  final DateTime fetchedAt;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'stars': stars,
    'pushedAt': pushedAt?.toIso8601String(),
    'defaultBranch': defaultBranch,
    'etag': etag,
    'fetchedAt': fetchedAt.toIso8601String(),
  };

  static StudyRepoMeta? fromJson(Map<String, dynamic> json) {
    final stars = json['stars'];
    final fetchedAt = DateTime.tryParse(json['fetchedAt'] as String? ?? '');
    if (stars is! int || fetchedAt == null) return null;
    return StudyRepoMeta(
      stars: stars,
      pushedAt: DateTime.tryParse(json['pushedAt'] as String? ?? ''),
      defaultBranch: json['defaultBranch'] as String?,
      etag: json['etag'] as String?,
      fetchedAt: fetchedAt,
    );
  }
}

/// Single file or directory item inside a GitHub repository tree.
@immutable
class StudyRepoEntry {
  const StudyRepoEntry({
    required this.name,
    required this.path,
    required this.isDirectory,
    this.sizeBytes = 0,
    this.downloadUrl,
    this.htmlUrl,
  });

  final String name;
  final String path;
  final bool isDirectory;
  final int sizeBytes;
  final String? downloadUrl;
  final String? htmlUrl;

  bool get isReadme =>
      !isDirectory && name.toLowerCase().startsWith('readme');

  String get extension {
    final dot = name.lastIndexOf('.');
    if (dot <= 0 || dot == name.length - 1) return '';
    return name.substring(dot + 1).toLowerCase();
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'name': name,
    'path': path,
    'isDirectory': isDirectory,
    'sizeBytes': sizeBytes,
    'downloadUrl': downloadUrl,
    'htmlUrl': htmlUrl,
  };

  static StudyRepoEntry? fromJson(Map<String, dynamic> json) {
    final name = json['name'] as String?;
    final path = json['path'] as String?;
    final isDir = json['isDirectory'] as bool?;
    if (name == null || path == null || isDir == null) return null;
    return StudyRepoEntry(
      name: name,
      path: path,
      isDirectory: isDir,
      sizeBytes: (json['sizeBytes'] as num?)?.toInt() ?? 0,
      downloadUrl: json['downloadUrl'] as String?,
      htmlUrl: json['htmlUrl'] as String?,
    );
  }
}

/// Cached directory listing returned by GitHub Contents API.
@immutable
class StudyDirectoryListing {
  const StudyDirectoryListing({
    required this.entries,
    required this.fetchedAt,
    this.etag,
  });

  final List<StudyRepoEntry> entries;
  final DateTime fetchedAt;
  final String? etag;

  StudyRepoEntry? get readmeEntry {
    for (final entry in entries) {
      if (entry.isReadme) return entry;
    }
    return null;
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'fetchedAt': fetchedAt.toIso8601String(),
    'etag': etag,
    'entries': [for (final e in entries) e.toJson()],
  };

  static StudyDirectoryListing? fromJson(Map<String, dynamic> json) {
    final fetchedAt = DateTime.tryParse(json['fetchedAt'] as String? ?? '');
    final rawEntries = json['entries'];
    if (fetchedAt == null || rawEntries is! List) return null;
    final entries = <StudyRepoEntry>[];
    for (final item in rawEntries) {
      if (item is! Map) return null;
      final parsed = StudyRepoEntry.fromJson(Map<String, dynamic>.from(item));
      if (parsed == null) return null;
      entries.add(parsed);
    }
    return StudyDirectoryListing(
      entries: entries,
      fetchedAt: fetchedAt,
      etag: json['etag'] as String?,
    );
  }
}

/// Raised when GitHub anonymous API rate limit (403/429) is reached.
class StudyRateLimitException implements Exception {
  const StudyRateLimitException({this.resetAt});

  final DateTime? resetAt;

  @override
  String toString() => 'GitHub API 访问频率受限，请稍后再试或使用加速网页直接浏览';
}

/// Formats byte sizes into concise labels (e.g. "2.4 MB").
String formatStudyFileSize(int bytes) {
  if (bytes <= 0) return '';
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
  if (bytes < 1024 * 1024 * 1024) {
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
  return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
}

/// Formats relative push time in concise Chinese without punctuation separators.
String formatStudyUpdatedAge(DateTime? pushedAt, {DateTime? now}) {
  if (pushedAt == null) return '社区维护';
  final ref = now ?? DateTime.now();
  final diff = ref.difference(pushedAt);
  if (diff.isNegative || diff.inHours < 24) return '今日更新';
  if (diff.inDays < 7) return '${diff.inDays} 天前更新';
  if (diff.inDays < 30) return '${(diff.inDays / 7).floor()} 周前更新';
  if (diff.inDays < 365) return '${(diff.inDays / 30).floor()} 个月前更新';
  return '${(diff.inDays / 365).floor()} 年前更新';
}

/// Formats GitHub star counts cleanly (e.g. 1.2k).
String formatStudyStarCount(int stars) {
  if (stars >= 1000) {
    return '${(stars / 1000).toStringAsFixed(1)}k';
  }
  return '$stars';
}
