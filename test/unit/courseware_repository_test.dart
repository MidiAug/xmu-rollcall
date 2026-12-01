import 'dart:convert';

import 'package:cookie_jar/cookie_jar.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xmu_rollcall/core/network/rate_limiter.dart';
import 'package:xmu_rollcall/core/network/tron_http_client.dart';
import 'package:xmu_rollcall/core/storage/secure_store.dart';
import 'package:xmu_rollcall/features/courseware/courseware_models.dart';
import 'package:xmu_rollcall/features/courseware/courseware_providers.dart';
import 'package:xmu_rollcall/features/courseware/courseware_repository.dart';

class _RouteAdapter implements HttpClientAdapter {
  _RouteAdapter(this.handler);

  final Future<ResponseBody> Function(RequestOptions options) handler;
  final List<RequestOptions> requests = [];

  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) {
    requests.add(options);
    return handler(options);
  }
}

ResponseBody _jsonResponse(Object payload, {int statusCode = 200}) =>
    ResponseBody.fromString(
      jsonEncode(payload),
      statusCode,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );

CoursewareRepository _buildRepo(_RouteAdapter adapter) => CoursewareRepository(
  http: TronHttpClient(
    store: SecureStore.memory(),
    dio: Dio()..httpClientAdapter = adapter,
    cookieJar: CookieJar(),
    rateLimiter: RateLimiter(minInterval: Duration.zero),
  ),
  requestGap: Duration.zero,
);

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  group('Courseware models & helpers', () {
    test('formatFileSize formats bytes, KB, MB, and GB accurately', () {
      expect(formatFileSize(0), '0 B');
      expect(formatFileSize(512), '512 B');
      expect(formatFileSize(1536), '1.5 KB');
      expect(formatFileSize(2 * 1024 * 1024), '2.0 MB');
      expect(formatFileSize(1610612736), '1.5 GB');
    });

    test('extractFileExtension and courseUploadTypeLabel classify uploads', () {
      expect(extractFileExtension('Lecture01.PDF'), 'pdf');
      expect(extractFileExtension('/dir/week2.slides.pptx'), 'pptx');
      expect(extractFileExtension('README'), '');

      const pdf = CourseUploadFile(id: 1, name: 'a.pdf', size: 100);
      const ppt = CourseUploadFile(id: 2, name: 'b.pptx', size: 100);
      const zip = CourseUploadFile(id: 3, name: 'c.zip', size: 100);
      const video = CourseUploadFile(id: 4, name: 'd.mp4', size: 100);
      const other = CourseUploadFile(id: 5, name: 'data.bin', size: 100);

      expect(pdf.typeBadgeLabel, 'PDF');
      expect(ppt.typeBadgeLabel, 'PPT');
      expect(zip.typeBadgeLabel, '压缩包');
      expect(video.typeBadgeLabel, '视频');
      expect(other.typeBadgeLabel, '附件');
      expect(
        pdf.blobUrl.toString(),
        'https://lnt.xmu.edu.cn/api/uploads/1/blob',
      );
    });

    test('htmlToPlainText strips scripts/tags and decodes entities', () {
      const html =
          '<p>第一行<br/>第二行 &amp; &lt;重点&gt;</p><script>alert(1)</script>';
      expect(htmlToPlainText(html), '第一行\n第二行 & <重点>');
    });

    test('groupMaterials orders by module.sort and places ungrouped last', () {
      final snapshot = CourseContentSnapshot(
        courseId: 101,
        fetchedAt: DateTime(2026, 11, 30, 10),
        modules: const [
          CourseModule(id: 20, name: '第二章 算法设计', sort: 2),
          CourseModule(id: 10, name: '第一章 绪论', sort: 1),
        ],
        activities: const [
          CourseMaterialActivity(
            id: 1,
            courseId: 101,
            moduleId: 20,
            title: '动态规划讲义',
            type: 'material',
            uploads: [
              CourseUploadFile(id: 201, name: 'dp_notes.pdf', size: 2048),
            ],
          ),
          CourseMaterialActivity(
            id: 2,
            courseId: 101,
            moduleId: 10,
            title: '课程简介',
            type: 'material',
            uploads: [
              CourseUploadFile(id: 101, name: 'intro.pptx', size: 1024),
              CourseUploadFile(
                id: 102,
                name: 'removed.pdf',
                size: 512,
                deleted: true,
              ),
            ],
          ),
          CourseMaterialActivity(
            id: 3,
            courseId: 101,
            moduleId: null,
            title: '往年样题',
            type: 'homework',
            uploads: [
              CourseUploadFile(id: 301, name: 'sample.zip', size: 4096),
            ],
          ),
          CourseMaterialActivity(
            id: 4,
            courseId: 101,
            moduleId: 10,
            title: '纯讨论活动',
            type: 'forum',
            uploads: [],
          ),
        ],
      );

      final groups = snapshot.groupMaterials();
      expect(groups.map((g) => g.title).toList(), [
        '第一章 绪论',
        '第二章 算法设计',
        '其他资料',
      ]);
      expect(groups[0].uploadCount, 1); // deleted upload excluded
      expect(groups[1].uploadCount, 1);
      expect(groups[2].uploadCount, 1);

      final filtered = snapshot.groupMaterials(query: 'dp_notes');
      expect(filtered.length, 1);
      expect(filtered.single.title, '第二章 算法设计');
      expect(filtered.single.activities.single.activeUploads.single.id, 201);
    });
  });

  group('CoursewareRepository', () {
    test('fetches and parses bulletins, modules, and activities', () async {
      final adapter = _RouteAdapter((options) async {
        final path = options.uri.path;
        if (path == '/api/courses/500/bulletins') {
          return _jsonResponse({
            'bulletins': [
              {
                'id': 9001,
                'title': '期中考试时间通知',
                'content': '<p>请于<strong>周五</strong>参加考试。</p>',
                'created_at': '2026-11-20T08:00:00Z',
                'updated_at': '2026-11-21T08:00:00Z',
                'created_by': {'name': '王教授'},
                'uploads': [
                  {
                    'id': 77,
                    'name': '考场安排.pdf',
                    'size': 2097152,
                    'allow_download': true,
                  },
                ],
              },
            ],
          });
        }
        if (path == '/api/courses/500/modules') {
          return _jsonResponse({
            'modules': [
              {
                'id': 11,
                'name': '第一周 导论',
                'sort': 1,
                'is_hidden': false,
                'teaching_week_ids': [1],
              },
            ],
          });
        }
        if (path == '/api/courses/500/activities') {
          return _jsonResponse({
            'activities': [
              {
                'id': 301,
                'course_id': 500,
                'module_id': 11,
                'title': '第一讲课件',
                'type': 'material',
                'published': true,
                'data': {'description': '<p>配套讲义</p>'},
                'uploads': [
                  {
                    'id': 88,
                    'reference_id': 99,
                    'name': 'lecture1.pptx',
                    'size': 3145728,
                    'type': 'presentation',
                    'status': 'ready',
                    'allow_download': false,
                    'origin_allow_download': false,
                    'deleted': false,
                  },
                ],
              },
            ],
          });
        }
        return _jsonResponse({}, statusCode: 404);
      });

      final repo = _buildRepo(adapter);
      final snapshot = await repo.fetchCourseContent(500);

      expect(adapter.requests.map((r) => r.uri.path).toList(), [
        '/api/courses/500/bulletins',
        '/api/courses/500/modules',
        '/api/courses/500/activities',
      ]);
      expect(snapshot.partialErrors, isEmpty);
      expect(snapshot.bulletins.single.title, '期中考试时间通知');
      expect(snapshot.bulletins.single.authorName, '王教授');
      expect(snapshot.bulletins.single.plainTextContent, '请于周五参加考试。');
      expect(snapshot.bulletins.single.activeUploads.single.formattedSize, '2.0 MB');
      expect(snapshot.modules.single.name, '第一周 导论');
      expect(snapshot.activities.single.activeUploads.single.allowDownload, isFalse);
      expect(
        CoursewareRepository.uploadBlobUri(88).toString(),
        'https://lnt.xmu.edu.cn/api/uploads/88/blob',
      );
    });

    test('tolerates partial failure when modules endpoint fails', () async {
      final adapter = _RouteAdapter((options) async {
        final path = options.uri.path;
        if (path.endsWith('/bulletins')) {
          return _jsonResponse({
            'bulletins': [
              {'id': 1, 'title': '正常公告', 'content': '正文'},
            ],
          });
        }
        if (path.endsWith('/modules')) {
          return _jsonResponse({'error': 'server error'}, statusCode: 500);
        }
        if (path.endsWith('/activities')) {
          return _jsonResponse({
            'activities': [
              {
                'id': 2,
                'course_id': 600,
                'module_id': 99,
                'title': '无章节课件',
                'type': 'material',
                'uploads': [
                  {'id': 55, 'name': 'notes.pdf', 'size': 1024},
                ],
              },
            ],
          });
        }
        return _jsonResponse({}, statusCode: 404);
      });

      final repo = _buildRepo(adapter);
      final snapshot = await repo.fetchCourseContent(600);

      expect(snapshot.bulletins.length, 1);
      expect(snapshot.modules, isEmpty);
      expect(snapshot.activities.length, 1);
      expect(snapshot.partialErrors, contains('章节目录暂不可用'));
      // Falls back into "其他资料" group cleanly.
      expect(snapshot.groupMaterials().single.title, '其他资料');
    });

    test('downloadUpload refuses files with allowDownload == false', () async {
      final adapter = _RouteAdapter((_) async => _jsonResponse({}));
      final repo = _buildRepo(adapter);
      const restricted = CourseUploadFile(
        id: 10,
        name: 'restricted.pdf',
        size: 1024,
        allowDownload: false,
      );

      await expectLater(
        () => repo.downloadUpload(restricted, savePath: 'dummy.pdf'),
        throwsA(isA<StateError>()),
      );
      expect(adapter.requests, isEmpty);
    });
  });

  group('CoursewareDiskCache', () {
    test('roundtrips snapshots and isolates by ownerId, userId, and courseId', () async {
      final snapA = CourseContentSnapshot(
        courseId: 101,
        fetchedAt: DateTime.utc(2026, 11, 30, 8, 0),
        bulletins: const [
          CourseBulletin(id: 1, title: '主账号公告', content: 'A'),
        ],
      );
      final snapAssist = CourseContentSnapshot(
        courseId: 101,
        fetchedAt: DateTime.utc(2026, 11, 30, 9, 0),
        bulletins: const [
          CourseBulletin(id: 2, title: '协助账号公告', content: 'B'),
        ],
      );

      await CoursewareDiskCache.write(ownerId: 1, userId: 1, snapshot: snapA);
      await CoursewareDiskCache.write(
        ownerId: 1,
        userId: 2,
        snapshot: snapAssist,
      );

      expect(
        CoursewareDiskCache.keyFor(ownerId: 1, userId: 2, courseId: 101),
        'courseware_v1_1_2_c_101',
      );

      final readA = await CoursewareDiskCache.read(
        ownerId: 1,
        userId: 1,
        courseId: 101,
      );
      final readAssist = await CoursewareDiskCache.read(
        ownerId: 1,
        userId: 2,
        courseId: 101,
      );
      final readMiss = await CoursewareDiskCache.read(
        ownerId: 1,
        userId: 1,
        courseId: 999,
      );

      expect(readA?.bulletins.single.title, '主账号公告');
      expect(readAssist?.bulletins.single.title, '协助账号公告');
      expect(readMiss, isNull);
    });
  });
}
