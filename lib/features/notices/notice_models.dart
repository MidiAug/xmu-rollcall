import 'package:flutter/foundation.dart';

/// Top-level classification for a campus notice feed.
enum NoticeSourceCategory {
  university,
  college;

  String get label => switch (this) {
    NoticeSourceCategory.university => '校级',
    NoticeSourceCategory.college => '学院',
  };
}

/// Static definition of a public XMU notice source (zero login required).
@immutable
class NoticeSource {
  const NoticeSource({
    required this.id,
    required this.title,
    required this.category,
    required this.listUrl,
    required this.baseUrl,
    this.collegeKeywords = const <String>[],
    this.defaultForUndergrad = false,
    this.defaultForGrad = false,
  });

  final String id;
  final String title;
  final NoticeSourceCategory category;
  final String listUrl;
  final String baseUrl;
  final List<String> collegeKeywords;
  final bool defaultForUndergrad;
  final bool defaultForGrad;

  bool matchesCollege(String college) {
    final normalized = college.trim().toLowerCase();
    if (normalized.isEmpty || collegeKeywords.isEmpty) return false;
    for (final keyword in collegeKeywords) {
      final token = keyword.trim().toLowerCase();
      if (token.isNotEmpty && normalized.contains(token)) {
        return true;
      }
    }
    return false;
  }
}

/// A single parsed campus notice item from an official public website.
@immutable
class CampusNoticeItem {
  const CampusNoticeItem({
    required this.id,
    required this.sourceId,
    required this.sourceTitle,
    required this.title,
    required this.url,
    this.publishedAt,
    this.tags = const <String>[],
    this.suggestedAction,
  });

  final String id;
  final String sourceId;
  final String sourceTitle;
  final String title;
  final String url;
  final DateTime? publishedAt;
  final List<String> tags;
  final String? suggestedAction;

  Uri? get uri => Uri.tryParse(url);

  String get formattedDate {
    final dt = publishedAt;
    if (dt == null) return '';
    final y = dt.year.toString().padLeft(4, '0');
    final m = dt.month.toString().padLeft(2, '0');
    final d = dt.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'sourceId': sourceId,
    'sourceTitle': sourceTitle,
    'title': title,
    'url': url,
    if (publishedAt != null) 'publishedAt': publishedAt!.toIso8601String(),
    'tags': tags,
    if (suggestedAction != null) 'suggestedAction': suggestedAction,
  };

  static CampusNoticeItem? fromJson(Map<String, dynamic> json) {
    final id = json['id'] as String?;
    final sourceId = json['sourceId'] as String?;
    final sourceTitle = json['sourceTitle'] as String?;
    final title = json['title'] as String?;
    final url = json['url'] as String?;
    if (id == null ||
        id.isEmpty ||
        sourceId == null ||
        sourceId.isEmpty ||
        sourceTitle == null ||
        title == null ||
        title.isEmpty ||
        url == null ||
        url.isEmpty) {
      return null;
    }
    final rawDate = json['publishedAt'] as String?;
    final rawTags = json['tags'];
    final tags = rawTags is List
        ? rawTags.whereType<String>().where((t) => t.isNotEmpty).toList()
        : extractNoticeTags(title);
    return CampusNoticeItem(
      id: id,
      sourceId: sourceId,
      sourceTitle: sourceTitle,
      title: title,
      url: url,
      publishedAt: rawDate == null ? null : DateTime.tryParse(rawDate),
      tags: List<String>.unmodifiable(tags),
      suggestedAction: json['suggestedAction'] as String?,
    );
  }
}

const _tagRules = <({String tag, List<String> keywords})>[
  (tag: '评教', keywords: ['评教', '教学评价', '学生评教']),
  (tag: '奖学金', keywords: ['奖学金', '助学金', '奖助', '评奖', '评优', '励志']),
  (tag: '离留校', keywords: ['离校', '留校', '离留校', '假期去向', '寒假', '暑假', '返校']),
  (tag: '医保', keywords: ['医保', '医疗保险', '参保', '公费医疗', '报销']),
  (tag: '开题', keywords: ['开题', '中期考核', '答辩', '论文送审', '学位论文', '盲审']),
  (tag: '选课', keywords: ['选课', '退选', '补退选', '重修', '辅修', '转专业', '课程调整']),
  (tag: '考试', keywords: ['考试', '期末', '缓考', '补考', '四六级', 'cet', '考场']),
  (tag: '截止', keywords: ['截止', '最后一天', '逾期', '期限', '报名结束', '提交结束']),
];

/// Extracts high-signal campus action tags from a notice title.
List<String> extractNoticeTags(String title) {
  final normalized = title.trim().toLowerCase();
  if (normalized.isEmpty) return const <String>[];
  final matched = <String>[];
  for (final rule in _tagRules) {
    for (final keyword in rule.keywords) {
      if (normalized.contains(keyword)) {
        matched.add(rule.tag);
        break;
      }
    }
  }
  return List<String>.unmodifiable(matched);
}

/// Suggests a lightweight next-step label pointing to relevant campus workflows.
String? inferSuggestedAction({
  required String title,
  required List<String> tags,
  required String sourceId,
}) {
  if (tags.contains('选课') || tags.contains('评教') || tags.contains('考试')) {
    return '前往教务办理';
  }
  if (tags.contains('开题') || sourceId == 'gs') {
    return '查看研究生院指南';
  }
  if (tags.contains('奖学金') ||
      tags.contains('离留校') ||
      tags.contains('医保') ||
      sourceId == 'xsc') {
    return '查看学工与指南';
  }
  if (tags.contains('截止')) {
    return '留意截止日期';
  }
  return null;
}
