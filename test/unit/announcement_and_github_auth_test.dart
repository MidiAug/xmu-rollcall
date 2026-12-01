import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xmu_rollcall/core/cache/cache_registry.dart';
import 'package:xmu_rollcall/features/announcements/announcement_controller.dart';
import 'package:xmu_rollcall/features/announcements/announcement_models.dart';
import 'package:xmu_rollcall/features/announcements/announcement_service.dart';
import 'package:xmu_rollcall/features/github_auth/github_auth_service.dart';
import 'package:xmu_rollcall/features/study_resources/study_resource_github_client.dart';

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

ResponseBody _json(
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
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  group('Serverless announcements', () {
    test('matches version range, platform, expiry, and enforces HTTPS actions', () {
      final now = DateTime.utc(2026, 12, 1);
      final item = AppAnnouncement.fromJson({
        'id': 'notice-1',
        'revision': 2,
        'title': '测试公告',
        'body': '内容正文',
        'platforms': ['windows', 'android'],
        'minVersion': '1.2.0',
        'maxVersion': '1.10.0',
        'expiresAt': '2026-12-31T23:59:59Z',
        'actionUrl': 'http://insecure.example.com',
      })!;

      expect(
        item.matches(platform: 'windows', appVersion: '1.9.5', now: now),
        isTrue,
      );
      expect(
        item.matches(platform: 'windows', appVersion: '1.11.0', now: now),
        isFalse,
      );
      expect(
        item.matches(platform: 'ios', appVersion: '1.5.0', now: now),
        isFalse,
      );
      expect(
        item.matches(
          platform: 'windows',
          appVersion: '1.5.0',
          now: DateTime.utc(2027, 1, 1),
        ),
        isFalse,
      );
      // Non-HTTPS action URL is rejected.
      expect(item.safeActionUri, isNull);
    });

    test('falls back across free CDN endpoints and honors 304 ETag', () async {
      var mode = 'fallback';
      final adapter = _StubAdapter((options) async {
        if (mode == '304') {
          return ResponseBody.fromString('', 304);
        }
        if (options.uri.host == 'cdn1.example.com') {
          return ResponseBody.fromString('bad gateway', 502);
        }
        return _json(
          {
            'schema': 1,
            'items': [
              {
                'id': 'a1',
                'revision': 1,
                'title': '多源公告',
                'body': '主源失败后自动切换备源成功',
              },
            ],
          },
          headers: const {
            'etag': ['"v1"'],
          },
        );
      });
      final dio = Dio(BaseOptions(validateStatus: (s) => s != null && s < 500))
        ..httpClientAdapter = adapter;
      final service = AnnouncementService(
        dio: dio,
        endpoints: const [
          'https://cdn1.example.com/announcements.json',
          'https://cdn2.example.com/announcements.json',
        ],
      );

      final first = await service.fetchLatest();
      expect(first, isNotNull);
      expect(first!.items.length, 1);
      expect(first.etag, '"v1"');
      expect(adapter.requests.length, 2);

      mode = '304';
      final second = await service.fetchLatest(etag: '"v1"');
      expect(second, isNotNull);
      expect(second!.notModified, isTrue);
    });

    test('tracks dismissed revisions and keeps them across cache clear', () async {
      var revision = 1;
      var now = DateTime.utc(2026, 12, 1, 10);
      final adapter = _StubAdapter((options) async {
        return _json({
          'schema': 1,
          'items': [
            {
              'id': 'exam-notice',
              'revision': revision,
              'title': '期末提示',
              'body': '请核对考场',
            },
          ],
        });
      });
      final dio = Dio(BaseOptions(validateStatus: (s) => s != null && s < 500))
        ..httpClientAdapter = adapter;

      final container = ProviderContainer(
        overrides: [
          cacheClockProvider.overrideWithValue(() => now),
          announcementAppVersionProvider.overrideWith((ref) async => '1.5.0'),
          announcementServiceProvider.overrideWithValue(
            AnnouncementService(
              dio: dio,
              endpoints: const ['https://cdn.example.com/announcements.json'],
            ),
          ),
        ],
      );
      addTearDown(container.dispose);

      final ctrl = container.read(announcementControllerProvider.notifier);
      final first = await ctrl.check(force: true);
      expect(first?.id, 'exam-notice');

      await ctrl.markDismissed(first!);
      // Same revision is suppressed even after cooldown.
      now = now.add(const Duration(hours: 2));
      expect(await ctrl.check(), isNull);

      // Bumping revision resurfaces the announcement.
      revision = 2;
      now = now.add(const Duration(hours: 2));
      final updated = await ctrl.check();
      expect(updated?.revision, 2);

      expect(CacheRegistry.allRemoteDiskPrefixes, contains(announcementCachePrefix));
      expect(
        CacheRegistry.allRemoteDiskPrefixes,
        isNot(contains(announcementPrefsPrefix)),
      );
    });
  });

  group('GitHub PKCE browser OAuth & Star API', () {
    test('completes desktop loopback OAuth flow and stars repo', () async {
      final adapter = _StubAdapter((options) async {
        final path = options.uri.path;
        if (path == '/login/oauth/access_token') {
          final body = options.data as Map<String, dynamic>;
          expect(body['client_id'], 'Iv_test_client');
          expect(body['code'], 'oauth_code_123');
          expect((body['code_verifier'] as String).length, greaterThan(20));
          return _json({'access_token': 'gho_secret_token'});
        }
        if (path == '/user') {
          expect(
            options.headers['Authorization'],
            'Bearer gho_secret_token',
          );
          return _json({'login': 'xmu-student', 'avatar_url': 'https://a/b.png'});
        }
        if (path ==
            '/user/starred/${GithubAuthService.projectOwner}/${GithubAuthService.projectRepo}') {
          if (options.method == 'GET') {
            return ResponseBody.fromString('', 404);
          }
          if (options.method == 'PUT') {
            return ResponseBody.fromString('', 204);
          }
        }
        return ResponseBody.fromString('not found', 404);
      });
      final dio = Dio(BaseOptions(validateStatus: (s) => s != null && s < 500))
        ..httpClientAdapter = adapter;

      final service = GithubAuthService(
        dio: dio,
        clientId: 'Iv_test_client',
        launchExternalUrl: (authUri) async {
          expect(authUri.host, 'github.com');
          expect(authUri.queryParameters['code_challenge_method'], 'S256');
          final redirect = Uri.parse(authUri.queryParameters['redirect_uri']!);
          final state = authUri.queryParameters['state']!;
          // Simulate browser redirecting back to the local loopback server.
          final client = HttpClient();
          final req = await client.getUrl(
            redirect.replace(
              queryParameters: {'code': 'oauth_code_123', 'state': state},
            ),
          );
          final resp = await req.close();
          expect(resp.statusCode, 200);
          client.close(force: true);
          return true;
        },
      );

      final account = await service.authorizeViaBrowser();
      expect(account.login, 'xmu-student');
      expect(account.token, 'gho_secret_token');

      expect(await service.checkProjectStarred(account.token), isFalse);
      await service.starProject(account.token);
    });

    test('StudyResourceGithubClient sends Bearer token only to api.github.com', () async {
      final adapter = _StubAdapter((options) async {
        if (options.uri.host == 'api.github.com') {
          expect(options.headers['Authorization'], 'Bearer gho_token_1');
          return _json({'stargazers_count': 10, 'default_branch': 'main'});
        }
        return ResponseBody.fromString('not found', 404);
      });
      final dio = Dio(BaseOptions(validateStatus: (s) => s != null && s < 500))
        ..httpClientAdapter = adapter;
      final client = StudyResourceGithubClient(
        dio: dio,
        tokenProvider: () => 'gho_token_1',
      );
      final meta = await client.fetchRepoMeta('MidiAug', 'xmu-rollcall');
      expect(meta?.stars, 10);
    });
  });
}
