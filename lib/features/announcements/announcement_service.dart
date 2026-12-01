import 'dart:convert';

import 'package:dio/dio.dart';

import 'announcement_models.dart';

/// Result of fetching the static announcement feed.
class AnnouncementFetchResult {
  const AnnouncementFetchResult({
    required this.items,
    this.etag,
    this.notModified = false,
  });

  final List<AppAnnouncement> items;
  final String? etag;
  final bool notModified;
}

/// Fetches `site/announcements.json` via free CDN sources with automatic
/// multi-source fallback and ETag (`304 Not Modified`) zero-bandwidth checks.
class AnnouncementService {
  AnnouncementService({Dio? dio, List<String>? endpoints})
    : _dio =
          dio ??
          Dio(
            BaseOptions(
              connectTimeout: const Duration(seconds: 8),
              receiveTimeout: const Duration(seconds: 10),
              validateStatus: (status) => status != null && status < 500,
            ),
          ),
      _endpoints = endpoints ?? defaultEndpoints;

  static const String _overrideEndpoint = String.fromEnvironment(
    'ANNOUNCEMENTS_URL',
  );

  /// Multi-source free CDN list: optional custom Cloudflare Pages URL first,
  /// followed by jsDelivr mirrors and accelerated GitHub Raw fallback.
  static List<String> get defaultEndpoints => <String>[
    if (_overrideEndpoint.isNotEmpty) _overrideEndpoint,
    'https://fastly.jsdelivr.net/gh/MidiAug/xmu-rollcall@main/site/announcements.json',
    'https://gcore.jsdelivr.net/gh/MidiAug/xmu-rollcall@main/site/announcements.json',
    'https://gh-proxy.com/https://raw.githubusercontent.com/MidiAug/xmu-rollcall/main/site/announcements.json',
    'https://raw.githubusercontent.com/MidiAug/xmu-rollcall/main/site/announcements.json',
  ];

  final Dio _dio;
  final List<String> _endpoints;

  Future<AnnouncementFetchResult?> fetchLatest({String? etag}) async {
    for (final url in _endpoints) {
      try {
        final response = await _dio.get<dynamic>(
          url,
          options: Options(
            headers: <String, String>{
              'Accept': 'application/json',
              if (etag != null && etag.isNotEmpty) 'If-None-Match': etag,
            },
          ),
        );
        if (response.statusCode == 304) {
          return AnnouncementFetchResult(
            items: const <AppAnnouncement>[],
            etag: etag,
            notModified: true,
          );
        }
        if (response.statusCode != 200) continue;
        final raw = response.data is String
            ? jsonDecode(response.data as String)
            : response.data;
        if (raw is! Map) continue;
        final itemsRaw = raw['items'];
        if (itemsRaw is! List) continue;
        final parsed = <AppAnnouncement>[];
        for (final entry in itemsRaw) {
          if (entry is! Map) continue;
          final item = AppAnnouncement.fromJson(
            Map<String, dynamic>.from(entry),
          );
          if (item != null) parsed.add(item);
        }
        return AnnouncementFetchResult(
          items: parsed,
          etag: response.headers.value('etag'),
        );
      } catch (_) {
        // Fall through to the next CDN endpoint silently.
      }
    }
    return null;
  }
}
