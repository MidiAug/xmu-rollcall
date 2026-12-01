import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xmu_rollcall/features/notices/notice_client.dart';
import 'package:xmu_rollcall/features/notices/notice_models.dart';
import 'package:xmu_rollcall/features/notices/notice_sources.dart';

class _StubAdapter implements HttpClientAdapter {
  _StubAdapter(this.responses);

  final Map<String, String> responses;

  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final body = responses[options.uri.toString()];
    if (body == null) {
      return ResponseBody.fromString('Not Found', 404);
    }
    return ResponseBody.fromBytes(
      utf8.encode(body),
      200,
      headers: <String, List<String>>{
        Headers.contentTypeHeader: <String>['text/html; charset=utf-8'],
      },
    );
  }
}

void main() {
  group('CampusNoticeClient HTML list parsing & URL resolution', () {
    test('parses Boda-style <li> list, resolves relative URLs to https', () {
      final jwc = noticeSourceById('jwc')!;
      const html = '''
      <html>
        <head><script>var bad = '<a href="bad.htm">ignore</a>';</script></head>
        <body>
          <ul class="nav">
            <li><a href="index.htm">首页</a></li>
            <li><a href="javascript:void(0)">更多</a></li>
          </ul>
          <ul class="news_list">
            <li>
              <a href="info/1002/8891.htm" title="关于2026-2027学年春季学期本科生选课与评教的通知">关于2026-2027学年春季学期本科生选课...</a>
              <span class="date">2026-11-28</span>
            </li>
            <li>
              <a href="../info/1002/8890.htm">关于期末考试缓考申请截止时间的提醒</a>
              <span>2026/11/25</span>
            </li>
            <li>
              <a href="http://jwc.xmu.edu.cn/info/1002/8889.htm">2026年本科生转专业工作安排</a>
              <span>2026.11.20</span>
            </li>
          </ul>
        </body>
      </html>
      ''';

      final items = CampusNoticeClient.parseNoticeListHtml(html, jwc);
      expect(items, hasLength(3));

      expect(items[0].title, '关于2026-2027学年春季学期本科生选课与评教的通知');
      expect(items[0].url, 'https://jwc.xmu.edu.cn/info/1002/8891.htm');
      expect(items[0].formattedDate, '2026-11-28');
      expect(items[0].tags, containsAll(<String>['评教', '选课']));

      expect(items[1].url, 'https://jwc.xmu.edu.cn/info/1002/8890.htm');
      expect(items[1].formattedDate, '2026-11-25');
      expect(items[1].tags, containsAll(<String>['考试', '截止']));

      expect(items[2].url, 'https://jwc.xmu.edu.cn/info/1002/8889.htm');
      expect(items[2].formattedDate, '2026-11-20');
      expect(items[2].tags, contains('选课'));
    });

    test('parses Nanda-Star table <tr> list cleanly', () {
      final info = noticeSourceById('informatics')!;
      const html = '''
      <table>
        <tr>
          <td><a href="/info/1010/3201.htm">信息学院关于研究生学位论文开题答辩安排的通知</a></td>
          <td>2026-11-29</td>
        </tr>
        <tr>
          <td><a href="info/1010/3199.htm">信息学院寒假离留校登记通知</a></td>
          <td>2026-11-22</td>
        </tr>
      </table>
      ''';

      final items = CampusNoticeClient.parseNoticeListHtml(html, info);
      expect(items, hasLength(2));
      expect(items.first.url, 'https://informatics.xmu.edu.cn/info/1010/3201.htm');
      expect(items.first.tags, contains('开题'));
      expect(items.last.tags, contains('离留校'));
    });

    test('rejects unsafe or non-HTTP links in resolveNoticeUrl', () {
      expect(
        CampusNoticeClient.resolveNoticeUrl(
          'javascript:alert(1)',
          'https://jwc.xmu.edu.cn/',
        ),
        isNull,
      );
      expect(
        CampusNoticeClient.resolveNoticeUrl('#top', 'https://jwc.xmu.edu.cn/'),
        isNull,
      );
      expect(
        CampusNoticeClient.resolveNoticeUrl(
          'http://gs.xmu.edu.cn/info/1/2.htm',
          'https://gs.xmu.edu.cn/',
        ),
        'https://gs.xmu.edu.cn/info/1/2.htm',
      );
    });
  });

  group('CampusNoticeClient body extraction via injected Dio', () {
    test('strips scripts, styles, and tags while preserving readable paragraphs', () async {
      const articleUrl = 'https://jwc.xmu.edu.cn/info/1002/8891.htm';
      const html = '''
      <!DOCTYPE html>
      <html>
        <head>
          <style>.hidden { display: none; }</style>
          <script>window.alert("xss");</script>
        </head>
        <body>
          <div class="header">导航栏</div>
          <div id="vsb_content" class="v_news_content">
            <p>各学院、各位同学：</p>
            <p>本学期学生评教与下学期选课将于&nbsp;2026年12月1日启动。</p>
            <script>console.log("strip me");</script>
            <p>请在截止日期前登录教务系统完成确认。</p>
          </div>
        </body>
      </html>
      ''';

      final dio = Dio()..httpClientAdapter = _StubAdapter({articleUrl: html});
      final client = CampusNoticeClient(dio: dio);

      final text = await client.fetchNoticeBody(Uri.parse(articleUrl));
      expect(text, contains('各学院、各位同学：'));
      expect(text, contains('2026年12月1日启动'));
      expect(text, contains('请在截止日期前登录教务系统完成确认。'));
      expect(text, isNot(contains('<script')));
      expect(text, isNot(contains('window.alert')));
      expect(text, isNot(contains('strip me')));
      expect(text, isNot(contains('<p>')));
    });
  });

  group('extractNoticeTags & defaultSubscribedSourceIds', () {
    test('extracts all high-signal campus keywords', () {
      expect(extractNoticeTags('2026年本科生国家奖学金评审通知'), contains('奖学金'));
      expect(extractNoticeTags('关于大学生医保参保缴费及报销指南'), contains('医保'));
      expect(extractNoticeTags('博士生开题与中期考核安排'), contains('开题'));
      expect(extractNoticeTags('寒假离留校去向填报截止提醒'), containsAll(['离留校', '截止']));
      expect(extractNoticeTags('普通校园讲座预告'), isEmpty);
    });

    test('matches undergraduate and graduate default subscriptions with college', () {
      final undergradInfo = defaultSubscribedSourceIds(
        college: '信息学院',
        studentLevel: '本科生',
      );
      expect(undergradInfo, containsAll(<String>['jwc', 'xsc', 'informatics']));
      expect(undergradInfo, isNot(contains('gs')));

      final gradEcon = defaultSubscribedSourceIds(
        college: '王亚南经济研究院',
        studentLevel: '硕士研究生',
      );
      expect(gradEcon, containsAll(<String>['gs', 'xsc', 'soe']));
      expect(gradEcon, isNot(contains('jwc')));

      final unknown = defaultSubscribedSourceIds();
      expect(unknown, containsAll(<String>['jwc', 'gs', 'xsc']));
    });
  });
}
