import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xmu_rollcall/core/cache/cache_registry.dart';
import 'package:xmu_rollcall/features/study_resources/study_resource_catalog.dart';
import 'package:xmu_rollcall/features/study_resources/study_resource_github_client.dart';
import 'package:xmu_rollcall/features/study_resources/study_resource_models.dart';
import 'package:xmu_rollcall/features/study_resources/study_resource_providers.dart';

class _StubAdapter implements HttpClientAdapter {
  _StubAdapter(this._handler);

  final Future<ResponseBody> Function(RequestOptions options) _handler;
  final List<RequestOptions> requests = <RequestOptions>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) {
    requests.add(options);
    return _handler(options);
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody _jsonBody(
  Object body, {
  int statusCode = 200,
  Map<String, List<String>>? headers,
}) => ResponseBody.fromString(
  jsonEncode(body),
  statusCode,
  headers: {
    Headers.contentTypeHeader: [Headers.jsonContentType],
    ...?headers,
  },
);

void main() {
  group('StudyResourcePrefs mirror resolution', () {
    test('resolves autoMirror, direct, and custom HTTPS prefixes safely', () {
      const url = 'https://github.com/lovemaoli/XMU_SeLearning';
      const autoPrefs = StudyResourcePrefs(
        mirrorMode: StudyMirrorMode.autoMirror,
      );
      expect(
        autoPrefs.resolveWebUrl(url).toString(),
        '${StudyResourcePrefs.defaultWebMirrorPrefix}$url',
      );

      const directPrefs = StudyResourcePrefs(
        mirrorMode: StudyMirrorMode.direct,
      );
      expect(directPrefs.resolveWebUrl(url).toString(), url);

      const customPrefs = StudyResourcePrefs(
        mirrorMode: StudyMirrorMode.custom,
        customMirrorPrefix: 'https://mirror.example.org',
      );
      expect(
        customPrefs.resolveWebUrl(url).toString(),
        'https://mirror.example.org/$url',
      );

      // Non-HTTPS custom prefix falls back to direct URL.
      const invalidCustom = StudyResourcePrefs(
        mirrorMode: StudyMirrorMode.custom,
        customMirrorPrefix: 'http://insecure.example.org/',
      );
      expect(invalidCustom.resolveWebUrl(url).toString(), url);
    });
  });

  group('StudyResourceCatalog & cache registry contract', () {
    test('catalog matches student college and major keywords', () {
      final seRepo = studyResourceCatalog.firstWhere(
        (e) => e.id == 'xmu-se-learning',
      );
      expect(
        seRepo.matchesStudentProfile(college: '信息学院', major: '软件工程'),
        isTrue,
      );
      expect(
        seRepo.matchesStudentProfile(college: '经济学院', major: '金融学'),
        isFalse,
      );
    });

    test('CacheRegistry clears remote cache but preserves user prefs', () {
      final prefixes = CacheRegistry.allRemoteDiskPrefixes;
      expect(prefixes, contains(studyResourceCachePrefix));
      expect(prefixes, isNot(contains(studyResourcePrefsPrefix)));
    });
  });

  group('StudyResourceGithubClient', () {
    test('parses repo metadata, handles 304 ETag and 403 rate limit', () async {
      var mode = 'ok';
      final adapter = _StubAdapter((options) async {
        if (mode == '304') {
          return ResponseBody.fromString('', 304);
        }
        if (mode == 'limit') {
          return _jsonBody(
            {'message': 'API rate limit exceeded'},
            statusCode: 403,
            headers: const {
              'x-ratelimit-remaining': ['0'],
              'x-ratelimit-reset': ['1800000000'],
            },
          );
        }
        return _jsonBody(
          {
            'stargazers_count': 512,
            'pushed_at': '2026-11-28T10:00:00Z',
            'default_branch': 'main',
          },
          headers: const {
            'etag': ['W/"abc123"'],
          },
        );
      });
      final dio = Dio(BaseOptions(validateStatus: (s) => s != null && s < 500))
        ..httpClientAdapter = adapter;
      final client = StudyResourceGithubClient(
        dio: dio,
        now: () => DateTime.utc(2026, 11, 30, 12),
      );

      final meta = await client.fetchRepoMeta('lovemaoli', 'XMU_SeLearning');
      expect(meta, isNotNull);
      expect(meta!.stars, 512);
      expect(meta.defaultBranch, 'main');
      expect(meta.etag, 'W/"abc123"');

      mode = '304';
      final unchanged = await client.fetchRepoMeta(
        'lovemaoli',
        'XMU_SeLearning',
        etag: meta.etag,
      );
      expect(unchanged, isNull);
      expect(adapter.requests.last.headers['If-None-Match'], 'W/"abc123"');

      mode = 'limit';
      await expectLater(
        () => client.fetchRepoMeta('lovemaoli', 'XMU_SeLearning'),
        throwsA(isA<StudyRateLimitException>()),
      );
    });

    test('sorts directories before files and identifies README', () async {
      final adapter = _StubAdapter((options) async {
        return _jsonBody([
          {
            'name': 'README.md',
            'path': 'README.md',
            'type': 'file',
            'size': 2048,
            'download_url':
                'https://raw.githubusercontent.com/lovemaoli/XMU_SeLearning/main/README.md',
            'html_url':
                'https://github.com/lovemaoli/XMU_SeLearning/blob/main/README.md',
          },
          {
            'name': '大二上',
            'path': '大二上',
            'type': 'dir',
            'size': 0,
            'html_url':
                'https://github.com/lovemaoli/XMU_SeLearning/tree/main/%E5%A4%A7%E4%BA%8C%E4%B8%8A',
          },
          {
            'name': 'a-note.pdf',
            'path': 'a-note.pdf',
            'type': 'file',
            'size': 102400,
          },
        ]);
      });
      final dio = Dio(BaseOptions(validateStatus: (s) => s != null && s < 500))
        ..httpClientAdapter = adapter;
      final client = StudyResourceGithubClient(dio: dio);

      final listing = await client.fetchDirectory(
        'lovemaoli',
        'XMU_SeLearning',
        branch: 'main',
      );
      expect(listing, isNotNull);
      expect(listing!.entries.first.isDirectory, isTrue);
      expect(listing.entries.first.name, '大二上');
      expect(listing.entries[1].name, 'a-note.pdf');
      expect(listing.readmeEntry?.name, 'README.md');
    });

    test('fetchTextPreview falls back to direct URL when mirror fails', () async {
      const rawUrl = 'https://raw.githubusercontent.com/x/y/main/README.md';
      final adapter = _StubAdapter((options) async {
        if (options.uri.toString().startsWith(
          StudyResourcePrefs.defaultRawMirrorPrefix,
        )) {
          return ResponseBody.fromString('error', 502);
        }
        return ResponseBody.fromString('# Hello XMU', 200);
      });
      final dio = Dio(BaseOptions(validateStatus: (s) => s != null && s < 500))
        ..httpClientAdapter = adapter;
      final client = StudyResourceGithubClient(dio: dio);

      final text = await client.fetchTextPreview(
        rawUrl,
        prefs: const StudyResourcePrefs(mirrorMode: StudyMirrorMode.autoMirror),
      );
      expect(text, '# Hello XMU');
      expect(adapter.requests.length, 2);
    });
  });
}
