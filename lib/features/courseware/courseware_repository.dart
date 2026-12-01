import 'dart:async';

import 'package:dio/dio.dart';
import 'package:xmu_rollcall/core/network/rate_limiter.dart';
import 'package:xmu_rollcall/core/network/tron_endpoints.dart';
import 'package:xmu_rollcall/core/network/tron_http_client.dart';

import 'courseware_models.dart';

/// Fetches TronClass course bulletins, modules, material activities, and
/// authenticated upload blobs for a single course.
class CoursewareRepository {
  CoursewareRepository({
    required this.http,
    this.requestGap = const Duration(milliseconds: 150),
  });

  final TronHttpClient http;

  /// Polite serial spacing between the three course endpoints (KB-01).
  final Duration requestGap;

  static Uri bulletinsUri(int courseId) =>
      Uri.parse('${TronEndpoints.baseUrl}/api/courses/$courseId/bulletins');

  static Uri modulesUri(int courseId) =>
      Uri.parse('${TronEndpoints.baseUrl}/api/courses/$courseId/modules');

  static Uri activitiesUri(int courseId) =>
      Uri.parse('${TronEndpoints.baseUrl}/api/courses/$courseId/activities');

  /// Authenticated blob endpoint (302 redirects to `c-media.xmu.edu.cn`).
  static Uri uploadBlobUri(int uploadId) =>
      Uri.parse('${TronEndpoints.baseUrl}/api/uploads/$uploadId/blob');

  Future<CourseContentSnapshot> fetchCourseContent(
    int courseId, {
    CancelToken? cancelToken,
  }) async {
    await http.init();

    List<CourseBulletin> bulletins = const [];
    List<CourseModule> modules = const [];
    List<CourseMaterialActivity> activities = const [];
    final partialErrors = <String>[];
    Object? firstError;
    StackTrace? firstStack;
    var succeeded = 0;

    try {
      bulletins = await _fetchBulletins(courseId, cancelToken: cancelToken);
      succeeded++;
    } catch (error, stack) {
      if (_isCancelled(error)) rethrow;
      firstError ??= error;
      firstStack ??= stack;
      partialErrors.add('课程公告暂不可用');
    }

    await _pause(cancelToken);

    try {
      modules = await _fetchModules(courseId, cancelToken: cancelToken);
      succeeded++;
    } catch (error, stack) {
      if (_isCancelled(error)) rethrow;
      firstError ??= error;
      firstStack ??= stack;
      partialErrors.add('章节目录暂不可用');
    }

    await _pause(cancelToken);

    try {
      activities = await _fetchActivities(courseId, cancelToken: cancelToken);
      succeeded++;
    } catch (error, stack) {
      if (_isCancelled(error)) rethrow;
      firstError ??= error;
      firstStack ??= stack;
      partialErrors.add('课件资料暂不可用');
    }

    if (succeeded == 0 && firstError != null) {
      Error.throwWithStackTrace(firstError, firstStack ?? StackTrace.current);
    }

    return CourseContentSnapshot(
      courseId: courseId,
      fetchedAt: DateTime.now(),
      bulletins: bulletins,
      modules: modules,
      activities: activities,
      partialErrors: partialErrors,
    );
  }

  /// Downloads an allowed TronClass upload via the authenticated session.
  ///
  /// Respects [CourseUploadFile.allowDownload] and never bypasses server flags.
  Future<void> downloadUpload(
    CourseUploadFile file, {
    required String savePath,
    CancelToken? cancelToken,
    void Function(int received, int total)? onProgress,
  }) async {
    if (!file.allowDownload || file.deleted) {
      throw StateError('该课件未开放直接下载，请在网页中查看');
    }
    await http.init();
    final response = await http.dio.downloadUri(
      uploadBlobUri(file.id),
      savePath,
      cancelToken: cancelToken,
      onReceiveProgress: onProgress,
    );
    final status = response.statusCode ?? 0;
    if (status >= 400) {
      throw StateError('下载失败 ($status)');
    }
  }

  Future<List<CourseBulletin>> _fetchBulletins(
    int courseId, {
    CancelToken? cancelToken,
  }) async {
    final response = await http.getUri<dynamic>(
      bulletinsUri(courseId),
      priority: RequestPriority.normal,
      cancelToken: cancelToken,
    );
    if ((response.statusCode ?? 0) != 200) {
      throw StateError('获取课程公告失败 (${response.statusCode})');
    }
    final list = _extractList(response.data, const ['bulletins', 'data']);
    return [
      for (final raw in list)
        if (raw is Map)
          CourseBulletin.fromJson(Map<String, dynamic>.from(raw)),
    ];
  }

  Future<List<CourseModule>> _fetchModules(
    int courseId, {
    CancelToken? cancelToken,
  }) async {
    final response = await http.getUri<dynamic>(
      modulesUri(courseId),
      priority: RequestPriority.normal,
      cancelToken: cancelToken,
    );
    if ((response.statusCode ?? 0) != 200) {
      throw StateError('获取课程章节失败 (${response.statusCode})');
    }
    final list = _extractList(response.data, const ['modules', 'data']);
    return [
      for (final raw in list)
        if (raw is Map) CourseModule.fromJson(Map<String, dynamic>.from(raw)),
    ];
  }

  Future<List<CourseMaterialActivity>> _fetchActivities(
    int courseId, {
    CancelToken? cancelToken,
  }) async {
    final response = await http.getUri<dynamic>(
      activitiesUri(courseId),
      priority: RequestPriority.normal,
      cancelToken: cancelToken,
    );
    if ((response.statusCode ?? 0) != 200) {
      throw StateError('获取课程活动失败 (${response.statusCode})');
    }
    final list = _extractList(response.data, const ['activities', 'data']);
    return [
      for (final raw in list)
        if (raw is Map)
          CourseMaterialActivity.fromJson(Map<String, dynamic>.from(raw)),
    ];
  }

  Future<void> _pause(CancelToken? cancelToken) async {
    if (cancelToken?.isCancelled ?? false) {
      throw DioException.requestCancelled(
        requestOptions: RequestOptions(path: ''),
        reason: 'cancelled',
      );
    }
    if (requestGap > Duration.zero) {
      await Future<void>.delayed(requestGap);
    }
  }

  bool _isCancelled(Object error) =>
      error is DioException && error.type == DioExceptionType.cancel;

  List<dynamic> _extractList(Object? data, List<String> keys) {
    if (data is List) return data;
    if (data is Map) {
      for (final key in keys) {
        final value = data[key];
        if (value is List) return value;
      }
      return const [];
    }
    throw const FormatException('课程内容响应格式不支持');
  }
}
