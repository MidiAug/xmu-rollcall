import 'package:xmu_rollcall/core/text/html_plain_text.dart';

/// Top-level tab selection for the Courseware & Bulletins center.
enum CoursewareTab { materials, bulletins }

/// Formats a byte count into a concise, human-readable string (e.g. `2.0 MB`).
String formatFileSize(int bytes) {
  if (bytes <= 0) return '0 B';
  if (bytes < 1024) return '$bytes B';
  final kb = bytes / 1024;
  if (kb < 1024) {
    return '${kb.toStringAsFixed(kb >= 100 ? 0 : 1)} KB';
  }
  final mb = kb / 1024;
  if (mb < 1024) {
    return '${mb.toStringAsFixed(mb >= 100 ? 0 : 1)} MB';
  }
  final gb = mb / 1024;
  return '${gb.toStringAsFixed(gb >= 100 ? 0 : 1)} GB';
}

/// Extracts the lowercased file extension without a leading dot, or `''`.
String extractFileExtension(String fileName) {
  final trimmed = fileName.trim();
  if (trimmed.isEmpty) return '';
  final lastSlash = trimmed.lastIndexOf(RegExp(r'[/\\]'));
  final base = lastSlash >= 0 ? trimmed.substring(lastSlash + 1) : trimmed;
  final dot = base.lastIndexOf('.');
  if (dot <= 0 || dot == base.length - 1) return '';
  return base.substring(dot + 1).toLowerCase();
}

/// Converts TronClass HTML content to safe plain text without executing HTML.
String htmlToPlainText(String html) => readableHtmlText(html);

/// Produces a concise single-line plain-text summary from HTML content.
String summarizeHtmlText(String html, {int maxLength = 120}) {
  final plain = htmlToPlainText(html).replaceAll(RegExp(r'\s+'), ' ').trim();
  if (plain.length <= maxLength) return plain;
  return '${plain.substring(0, maxLength).trimRight()}…';
}

/// Maps a file extension or MIME/type hint to a short Chinese/standard badge.
String courseUploadTypeLabel(CourseUploadFile file) {
  final ext = file.extension;
  switch (ext) {
    case 'pdf':
      return 'PDF';
    case 'ppt':
    case 'pptx':
    case 'key':
      return 'PPT';
    case 'doc':
    case 'docx':
    case 'rtf':
      return 'DOCX';
    case 'xls':
    case 'xlsx':
    case 'csv':
      return '表格';
    case 'zip':
    case 'rar':
    case '7z':
    case 'tar':
    case 'gz':
    case 'bz2':
      return '压缩包';
    case 'mp4':
    case 'mov':
    case 'mkv':
    case 'avi':
    case 'webm':
    case 'flv':
      return '视频';
    case 'mp3':
    case 'wav':
    case 'm4a':
    case 'flac':
    case 'ogg':
      return '音频';
    case 'png':
    case 'jpg':
    case 'jpeg':
    case 'gif':
    case 'webp':
    case 'bmp':
    case 'svg':
      return '图片';
    case 'txt':
    case 'md':
      return '文本';
    case 'c':
    case 'cpp':
    case 'h':
    case 'py':
    case 'java':
    case 'dart':
    case 'js':
    case 'ts':
    case 'ipynb':
      return '代码';
  }
  final type = file.type.toLowerCase();
  if (type.contains('video')) return '视频';
  if (type.contains('audio')) return '音频';
  if (type.contains('image')) return '图片';
  if (type.contains('pdf')) return 'PDF';
  return '附件';
}

DateTime? _parseDateTime(Object? raw) {
  if (raw == null) return null;
  if (raw is DateTime) return raw.toLocal();
  if (raw is String && raw.trim().isNotEmpty) {
    return DateTime.tryParse(raw.trim())?.toLocal();
  }
  return null;
}

int _asInt(Object? raw, {int fallback = 0}) {
  if (raw is int) return raw;
  if (raw is num) return raw.toInt();
  if (raw is String) return int.tryParse(raw.trim()) ?? fallback;
  return fallback;
}

int? _asNullableInt(Object? raw) {
  if (raw == null) return null;
  if (raw is int) return raw;
  if (raw is num) return raw.toInt();
  if (raw is String) return int.tryParse(raw.trim());
  return null;
}

bool _asBool(Object? raw, {bool fallback = false}) {
  if (raw is bool) return raw;
  if (raw is num) return raw != 0;
  if (raw is String) {
    final lower = raw.trim().toLowerCase();
    if (lower == 'true' || lower == '1') return true;
    if (lower == 'false' || lower == '0') return false;
  }
  return fallback;
}

String _asString(Object? raw) => raw == null ? '' : raw.toString().trim();

/// One uploaded attachment on a TronClass material activity or course bulletin.
class CourseUploadFile {
  const CourseUploadFile({
    required this.id,
    this.referenceId,
    required this.name,
    required this.size,
    this.type = '',
    this.status = '',
    this.allowDownload = true,
    this.originAllowDownload = true,
    this.createdAt,
    this.updatedAt,
    this.deleted = false,
  });

  final int id;
  final int? referenceId;
  final String name;
  final int size;
  final String type;
  final String status;
  final bool allowDownload;
  final bool originAllowDownload;
  final DateTime? createdAt;
  final DateTime? updatedAt;
  final bool deleted;

  String get extension => extractFileExtension(name);
  String get formattedSize => formatFileSize(size);
  String get typeBadgeLabel => courseUploadTypeLabel(this);
  DateTime? get displayDate => updatedAt ?? createdAt;
  bool get canDownload => allowDownload && !deleted;

  /// Authenticated TronClass blob endpoint (302 redirects to `c-media.xmu.edu.cn`).
  Uri get blobUrl => Uri.parse('https://lnt.xmu.edu.cn/api/uploads/$id/blob');

  factory CourseUploadFile.fromJson(Map<String, dynamic> json) {
    return CourseUploadFile(
      id: _asInt(json['id']),
      referenceId: _asNullableInt(json['reference_id']),
      name: _asString(json['name']),
      size: _asInt(json['size']),
      type: _asString(json['type']),
      status: _asString(json['status']),
      allowDownload: _asBool(json['allow_download'], fallback: true),
      originAllowDownload: _asBool(
        json['origin_allow_download'],
        fallback: _asBool(json['allow_download'], fallback: true),
      ),
      createdAt: _parseDateTime(json['created_at']),
      updatedAt: _parseDateTime(json['updated_at']),
      deleted: _asBool(json['deleted']),
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'reference_id': referenceId,
    'name': name,
    'size': size,
    'type': type,
    'status': status,
    'allow_download': allowDownload,
    'origin_allow_download': originAllowDownload,
    'created_at': createdAt?.toUtc().toIso8601String(),
    'updated_at': updatedAt?.toUtc().toIso8601String(),
    'deleted': deleted,
  };
}

/// One TronClass course bulletin / announcement.
class CourseBulletin {
  const CourseBulletin({
    required this.id,
    required this.title,
    required this.content,
    this.authorName = '',
    this.createdAt,
    this.updatedAt,
    this.uploads = const [],
  });

  final int id;
  final String title;
  final String content;
  final String authorName;
  final DateTime? createdAt;
  final DateTime? updatedAt;
  final List<CourseUploadFile> uploads;

  String get plainTextContent => htmlToPlainText(content);
  String get summary => summarizeHtmlText(content);
  DateTime? get displayDate => updatedAt ?? createdAt;
  List<CourseUploadFile> get activeUploads =>
      uploads.where((u) => !u.deleted && u.id > 0).toList(growable: false);

  factory CourseBulletin.fromJson(Map<String, dynamic> json) {
    final createdBy = json['created_by'];
    final author = createdBy is Map
        ? _asString(createdBy['name'])
        : _asString(json['author_name']);
    final rawUploads = json['uploads'];
    final uploads = <CourseUploadFile>[
      if (rawUploads is List)
        for (final item in rawUploads)
          if (item is Map)
            CourseUploadFile.fromJson(Map<String, dynamic>.from(item)),
    ];
    return CourseBulletin(
      id: _asInt(json['id']),
      title: _asString(json['title']),
      content: _asString(json['content']),
      authorName: author,
      createdAt: _parseDateTime(json['created_at']),
      updatedAt: _parseDateTime(json['updated_at']),
      uploads: uploads,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'content': content,
    'created_by': {'name': authorName},
    'created_at': createdAt?.toUtc().toIso8601String(),
    'updated_at': updatedAt?.toUtc().toIso8601String(),
    'uploads': [for (final u in uploads) u.toJson()],
  };
}

/// One TronClass course chapter / module.
class CourseModule {
  const CourseModule({
    required this.id,
    required this.name,
    this.sort = 0,
    this.isHidden = false,
    this.teachingWeekIds = const [],
  });

  final int id;
  final String name;
  final int sort;
  final bool isHidden;
  final List<int> teachingWeekIds;

  factory CourseModule.fromJson(Map<String, dynamic> json) {
    final rawWeeks = json['teaching_week_ids'];
    final weeks = <int>[
      if (rawWeeks is List)
        for (final w in rawWeeks)
          if (_asNullableInt(w) != null) _asNullableInt(w)!,
    ];
    return CourseModule(
      id: _asInt(json['id']),
      name: _asString(json['name']),
      sort: _asInt(json['sort']),
      isHidden: _asBool(json['is_hidden']),
      teachingWeekIds: weeks,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'sort': sort,
    'is_hidden': isHidden,
    'teaching_week_ids': teachingWeekIds,
  };
}

/// One TronClass course activity that may carry courseware uploads.
class CourseMaterialActivity {
  const CourseMaterialActivity({
    required this.id,
    required this.courseId,
    this.moduleId,
    required this.title,
    required this.type,
    this.description = '',
    this.createdAt,
    this.updatedAt,
    this.startTime,
    this.endTime,
    this.published = true,
    this.uploads = const [],
  });

  final int id;
  final int courseId;
  final int? moduleId;
  final String title;
  final String type;
  final String description;
  final DateTime? createdAt;
  final DateTime? updatedAt;
  final DateTime? startTime;
  final DateTime? endTime;
  final bool published;
  final List<CourseUploadFile> uploads;

  List<CourseUploadFile> get activeUploads =>
      uploads.where((u) => !u.deleted && u.id > 0).toList(growable: false);

  /// Activities explicitly typed `material` or carrying any active attachment.
  bool get isMaterialEntry => type == 'material' || activeUploads.isNotEmpty;

  String get plainDescription => htmlToPlainText(description);
  DateTime? get displayDate => updatedAt ?? createdAt;

  CourseMaterialActivity copyWithUploads(List<CourseUploadFile> nextUploads) =>
      CourseMaterialActivity(
        id: id,
        courseId: courseId,
        moduleId: moduleId,
        title: title,
        type: type,
        description: description,
        createdAt: createdAt,
        updatedAt: updatedAt,
        startTime: startTime,
        endTime: endTime,
        published: published,
        uploads: nextUploads,
      );

  factory CourseMaterialActivity.fromJson(Map<String, dynamic> json) {
    final data = json['data'];
    final description = data is Map
        ? _asString(data['description'])
        : _asString(json['description']);
    final rawUploads = json['uploads'];
    final uploads = <CourseUploadFile>[
      if (rawUploads is List)
        for (final item in rawUploads)
          if (item is Map)
            CourseUploadFile.fromJson(Map<String, dynamic>.from(item)),
    ];
    return CourseMaterialActivity(
      id: _asInt(json['id']),
      courseId: _asInt(json['course_id']),
      moduleId: _asNullableInt(json['module_id']),
      title: _asString(json['title']),
      type: _asString(json['type']),
      description: description,
      createdAt: _parseDateTime(json['created_at']),
      updatedAt: _parseDateTime(json['updated_at']),
      startTime: _parseDateTime(json['start_time']),
      endTime: _parseDateTime(json['end_time']),
      published: _asBool(json['published'], fallback: true),
      uploads: uploads,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'course_id': courseId,
    'module_id': moduleId,
    'title': title,
    'type': type,
    'data': {'description': description},
    'created_at': createdAt?.toUtc().toIso8601String(),
    'updated_at': updatedAt?.toUtc().toIso8601String(),
    'start_time': startTime?.toUtc().toIso8601String(),
    'end_time': endTime?.toUtc().toIso8601String(),
    'published': published,
    'uploads': [for (final u in uploads) u.toJson()],
  };
}

/// Grouped material activities belonging to a single module (or "其他资料").
class CourseMaterialGroup {
  const CourseMaterialGroup({
    this.module,
    required this.title,
    required this.activities,
  });

  final CourseModule? module;
  final String title;
  final List<CourseMaterialActivity> activities;

  int get uploadCount =>
      activities.fold<int>(0, (sum, a) => sum + a.activeUploads.length);
}

/// Complete cached snapshot of one course's bulletins, modules, and activities.
class CourseContentSnapshot {
  const CourseContentSnapshot({
    required this.courseId,
    required this.fetchedAt,
    this.bulletins = const [],
    this.modules = const [],
    this.activities = const [],
    this.partialErrors = const [],
  });

  static const ungroupedTitle = '其他资料';

  final int courseId;
  final DateTime fetchedAt;
  final List<CourseBulletin> bulletins;
  final List<CourseModule> modules;
  final List<CourseMaterialActivity> activities;
  final List<String> partialErrors;

  bool get isEmpty => bulletins.isEmpty && materialActivities.isEmpty;

  List<CourseMaterialActivity> get materialActivities =>
      activities.where((a) => a.isMaterialEntry).toList(growable: false);

  /// Returns material activities grouped by [CourseModule.sort], with an
  /// "其他资料" bucket for items without a matching module.
  List<CourseMaterialGroup> groupMaterials({String query = ''}) {
    final normalizedQuery = query.trim().toLowerCase();
    final sortedModules = List<CourseModule>.of(modules)
      ..sort((a, b) {
        final cmp = a.sort.compareTo(b.sort);
        return cmp != 0 ? cmp : a.id.compareTo(b.id);
      });
    final moduleById = <int, CourseModule>{
      for (final m in sortedModules) m.id: m,
    };

    final grouped = <int?, List<CourseMaterialActivity>>{};
    for (final activity in materialActivities) {
      final module = activity.moduleId != null
          ? moduleById[activity.moduleId!]
          : null;
      final moduleName = module?.name ?? ungroupedTitle;

      CourseMaterialActivity? matched;
      if (normalizedQuery.isEmpty) {
        matched = activity;
      } else {
        final matchesMeta =
            activity.title.toLowerCase().contains(normalizedQuery) ||
            moduleName.toLowerCase().contains(normalizedQuery) ||
            activity.plainDescription.toLowerCase().contains(normalizedQuery);
        if (matchesMeta) {
          matched = activity;
        } else {
          final matchingUploads = activity.activeUploads
              .where((u) => u.name.toLowerCase().contains(normalizedQuery))
              .toList(growable: false);
          if (matchingUploads.isNotEmpty) {
            matched = activity.copyWithUploads(matchingUploads);
          }
        }
      }
      if (matched == null) continue;
      final bucketKey = module?.id;
      (grouped[bucketKey] ??= <CourseMaterialActivity>[]).add(matched);
    }

    final result = <CourseMaterialGroup>[];
    for (final module in sortedModules) {
      final list = grouped[module.id];
      if (list == null || list.isEmpty) continue;
      result.add(
        CourseMaterialGroup(
          module: module,
          title: module.name.isEmpty ? '章节 ${module.id}' : module.name,
          activities: List<CourseMaterialActivity>.unmodifiable(list),
        ),
      );
    }
    final ungrouped = grouped[null];
    if (ungrouped != null && ungrouped.isNotEmpty) {
      result.add(
        CourseMaterialGroup(
          title: ungroupedTitle,
          activities: List<CourseMaterialActivity>.unmodifiable(ungrouped),
        ),
      );
    }
    return List<CourseMaterialGroup>.unmodifiable(result);
  }

  /// Filters and sorts bulletins newest-first by [query].
  List<CourseBulletin> filterBulletins({String query = ''}) {
    final normalizedQuery = query.trim().toLowerCase();
    final filtered = bulletins
        .where((b) {
          if (normalizedQuery.isEmpty) return true;
          if (b.title.toLowerCase().contains(normalizedQuery)) return true;
          if (b.authorName.toLowerCase().contains(normalizedQuery)) return true;
          if (b.plainTextContent.toLowerCase().contains(normalizedQuery)) {
            return true;
          }
          return b.activeUploads.any(
            (u) => u.name.toLowerCase().contains(normalizedQuery),
          );
        })
        .toList();
    filtered.sort((a, b) {
      final ad = a.displayDate;
      final bd = b.displayDate;
      if (ad != null && bd != null) {
        final cmp = bd.compareTo(ad);
        if (cmp != 0) return cmp;
      } else if (bd != null) {
        return 1;
      } else if (ad != null) {
        return -1;
      }
      return b.id.compareTo(a.id);
    });
    return List<CourseBulletin>.unmodifiable(filtered);
  }

  factory CourseContentSnapshot.fromJson(Map<String, dynamic> json) {
    final rawBulletins = json['bulletins'];
    final rawModules = json['modules'];
    final rawActivities = json['activities'];
    final rawErrors = json['partial_errors'];
    return CourseContentSnapshot(
      courseId: _asInt(json['course_id']),
      fetchedAt:
          _parseDateTime(json['fetched_at']) ??
          DateTime.fromMillisecondsSinceEpoch(0),
      bulletins: [
        if (rawBulletins is List)
          for (final item in rawBulletins)
            if (item is Map)
              CourseBulletin.fromJson(Map<String, dynamic>.from(item)),
      ],
      modules: [
        if (rawModules is List)
          for (final item in rawModules)
            if (item is Map)
              CourseModule.fromJson(Map<String, dynamic>.from(item)),
      ],
      activities: [
        if (rawActivities is List)
          for (final item in rawActivities)
            if (item is Map)
              CourseMaterialActivity.fromJson(Map<String, dynamic>.from(item)),
      ],
      partialErrors: [
        if (rawErrors is List)
          for (final e in rawErrors)
            if (_asString(e).isNotEmpty) _asString(e),
      ],
    );
  }

  Map<String, dynamic> toJson() => {
    'course_id': courseId,
    'fetched_at': fetchedAt.toUtc().toIso8601String(),
    'bulletins': [for (final b in bulletins) b.toJson()],
    'modules': [for (final m in modules) m.toJson()],
    'activities': [for (final a in activities) a.toJson()],
    'partial_errors': partialErrors,
  };
}
