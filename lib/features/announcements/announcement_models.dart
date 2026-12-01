import 'package:flutter/foundation.dart';

/// Severity level for in-app announcements.
enum AnnouncementLevel {
  info,
  warning;

  static AnnouncementLevel parse(String? raw) =>
      raw?.toLowerCase() == 'warning'
      ? AnnouncementLevel.warning
      : AnnouncementLevel.info;
}

/// Structured serverless announcement fetched from static CDN JSON.
@immutable
class AppAnnouncement {
  const AppAnnouncement({
    required this.id,
    required this.revision,
    required this.title,
    required this.body,
    this.level = AnnouncementLevel.info,
    this.platforms = const <String>[],
    this.minVersion,
    this.maxVersion,
    this.expiresAt,
    this.actionLabel,
    this.actionUrl,
  });

  final String id;
  final int revision;
  final String title;
  final String body;
  final AnnouncementLevel level;
  final List<String> platforms;
  final String? minVersion;
  final String? maxVersion;
  final DateTime? expiresAt;
  final String? actionLabel;
  final String? actionUrl;

  /// Only HTTPS action links are permitted from remote JSON.
  Uri? get safeActionUri {
    final raw = actionUrl?.trim();
    if (raw == null || raw.isEmpty) return null;
    final uri = Uri.tryParse(raw);
    if (uri == null || !uri.hasScheme || uri.scheme.toLowerCase() != 'https') {
      return null;
    }
    return uri;
  }

  /// Checks whether this announcement applies to [platform], [appVersion], and [now].
  bool matches({
    required String platform,
    required String appVersion,
    required DateTime now,
  }) {
    if (expiresAt != null && now.isAfter(expiresAt!)) return false;
    if (platforms.isNotEmpty &&
        !platforms.any((p) => p.toLowerCase() == platform.toLowerCase())) {
      return false;
    }
    if (minVersion != null &&
        minVersion!.trim().isNotEmpty &&
        compareAnnouncementVersion(appVersion, minVersion!) < 0) {
      return false;
    }
    if (maxVersion != null &&
        maxVersion!.trim().isNotEmpty &&
        compareAnnouncementVersion(appVersion, maxVersion!) > 0) {
      return false;
    }
    return true;
  }

  static AppAnnouncement? fromJson(Map<String, dynamic> json) {
    final id = (json['id'] as String?)?.trim() ?? '';
    final title = (json['title'] as String?)?.trim() ?? '';
    final body = (json['body'] as String?)?.trim() ?? '';
    final revision = (json['revision'] as num?)?.toInt() ?? 1;
    if (id.isEmpty || title.isEmpty || body.isEmpty || revision <= 0) {
      return null;
    }
    final rawPlatforms = json['platforms'];
    final platforms = <String>[
      if (rawPlatforms is List)
        for (final p in rawPlatforms)
          if (p is String && p.trim().isNotEmpty) p.trim().toLowerCase(),
    ];
    return AppAnnouncement(
      id: id,
      revision: revision,
      title: title,
      body: body,
      level: AnnouncementLevel.parse(json['level'] as String?),
      platforms: platforms,
      minVersion: (json['minVersion'] as String?)?.trim(),
      maxVersion: (json['maxVersion'] as String?)?.trim(),
      expiresAt: DateTime.tryParse(json['expiresAt'] as String? ?? ''),
      actionLabel: (json['actionLabel'] as String?)?.trim(),
      actionUrl: (json['actionUrl'] as String?)?.trim(),
    );
  }
}

/// Compares dotted semantic versions like `1.2.3` vs `1.10.0` (ignores `+build`).
int compareAnnouncementVersion(String a, String b) {
  List<int> parseParts(String raw) {
    final clean = raw.trim().replaceFirst(RegExp(r'^[vV]'), '').split('+').first;
    final core = clean.split('-').first;
    return core.split('.').map((s) => int.tryParse(s) ?? 0).toList();
  }

  final pa = parseParts(a);
  final pb = parseParts(b);
  final len = pa.length > pb.length ? pa.length : pb.length;
  for (var i = 0; i < len; i++) {
    final va = i < pa.length ? pa[i] : 0;
    final vb = i < pb.length ? pb[i] : 0;
    if (va != vb) return va.compareTo(vb);
  }
  return 0;
}
