import 'dart:convert';
import 'dart:typed_data';

import 'package:cookie_jar/cookie_jar.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xmu_rollcall/core/cache/cache_registry.dart';
import 'package:xmu_rollcall/core/network/rate_limiter.dart';
import 'package:xmu_rollcall/features/academic/academic_access.dart';
import 'package:xmu_rollcall/features/academic/academic_identity.dart';
import 'package:xmu_rollcall/features/browser/browser_session.dart';
import 'package:xmu_rollcall/features/finance/finance_providers.dart';

class _FakeAdapter implements HttpClientAdapter {
  _FakeAdapter(this.handler);

  final ResponseBody Function(RequestOptions options) handler;
  final List<Uri> requestedUris = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requestedUris.add(options.uri);
    return handler(options);
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody _textResponse(
  String body, {
  int statusCode = 200,
  Map<String, List<String>>? headers,
}) => ResponseBody.fromBytes(
  Uint8List.fromList(utf8.encode(body)),
  statusCode,
  headers: {
    Headers.contentTypeHeader: ['text/html; charset=utf-8'],
    ...?headers,
  },
);

class _StubFinanceClient extends FinanceClient {
  _StubFinanceClient({required this.onFetch})
    : super(limiter: RateLimiter(minInterval: Duration.zero));

  final Future<FinanceSnapshot> Function() onFetch;
  int connectCalls = 0;
  int fetchCalls = 0;

  @override
  Future<void> connect({
    required String username,
    String? password,
    CookieJar? sso,
  }) async {
    connectCalls++;
  }

  @override
  Future<FinanceSnapshot> fetchSnapshot() async {
    fetchCalls++;
    return onFetch();
  }
}

void main() {
  group('Finance HTML parsers', () {
    test('parseFinanceCurrentFeesHtml parses non-empty arrears & entities', () {
      const html = '''
      <html><body>
        <table id="table_xm">
          <tr>
            <th>收费期间</th><th>收费项目</th><th>收费起始</th><th>收费终止</th>
            <th>收费状态</th><th>收费类型</th><th>应缴金额</th><th>实缴金额</th>
            <th>欠费金额</th><th>支付状态</th>
          </tr>
          <tr>
            <td>2026-2027学年</td>
            <td><span>本科学费 &amp; 培养费</span></td>
            <td>2026-09-01</td>
            <td>2026-09-30</td>
            <td>正常收费</td>
            <td>学宿费</td>
            <td>￥5,460.00</td>
            <td>￥0.00</td>
            <td>￥5,460.00</td>
            <td>未交清</td>
          </tr>
          <tr>
            <td>2025-2026学年</td>
            <td>住宿费</td>
            <td>2025-09-01</td>
            <td>2025-09-30</td>
            <td>正常收费</td>
            <td>学宿费</td>
            <td>¥1,200.00</td>
            <td>¥1,200.00</td>
            <td>¥0.00</td>
            <td>已交清</td>
          </tr>
          <tr>
            <td>总共</td><td>2</td><td>条记录</td><td></td><td>总共</td>
            <td>1</td><td>页</td><td></td><td>最首页</td><td>前一页</td>
          </tr>
        </table>
      </body></html>
      ''';

      final items = parseFinanceCurrentFeesHtml(html);
      expect(items, hasLength(2));
      expect(items[0].period, '2026-2027学年');
      expect(items[0].name, '本科学费 & 培养费');
      expect(items[0].payableAmount, 5460.0);
      expect(items[0].paidAmount, 0.0);
      expect(items[0].arrearsAmount, 5460.0);
      expect(items[0].isUnpaid, isTrue);
      expect(items[1].isUnpaid, isFalse);
      expect(items[1].paidAmount, 1200.0);
    });

    test('parseFinanceCurrentFeesHtml handles empty arrears and malformed HTML', () {
      const emptyHtml = '''
      <table id="table_xm">
        <tr><th>收费期间</th><th>收费项目</th></tr>
        <tr><td colspan="10">没有欠费！</td></tr>
      </table>
      ''';
      expect(parseFinanceCurrentFeesHtml(emptyHtml), isEmpty);
      expect(parseFinanceCurrentFeesHtml('<div>broken html'), isEmpty);
      expect(parseFinanceCurrentFeesHtml(''), isEmpty);
    });

    test('parseFinanceReceiptsHtml resolves BillView.aspx?pid=... links', () {
      const html = '''
      <table id="Table1">
        <tr>
          <td>收费单号</td><td>收费日期</td><td>制单人</td>
          <td>电子票据</td><td>操作列</td><td>票据申请及查询</td>
        </tr>
        <tr>
          <td>BILL20260001</td>
          <td>2026-09-05</td>
          <td>系统自动</td>
          <td><a href="../../BillView.aspx?pid=FAKEPID001">查看电子票据</a></td>
          <td>详情</td>
          <td>已开具电子票据</td>
        </tr>
        <tr>
          <td>BILL20260002</td>
          <td>2026-09-06</td>
          <td>财务窗口</td>
          <td>纸质票据</td>
          <td>—</td>
          <td></td>
        </tr>
      </table>
      ''';

      final records = parseFinanceReceiptsHtml(html);
      expect(records, hasLength(2));
      expect(records[0].billNo, 'BILL20260001');
      expect(records[0].payDate, '2026-09-05');
      expect(records[0].creator, '系统自动');
      expect(
        records[0].receiptUrl,
        'https://cwcxsjf.xmu.edu.cn/wsyh/BillView.aspx?pid=FAKEPID001',
      );
      expect(records[0].hasReceiptUrl, isTrue);
      expect(records[1].billNo, 'BILL20260002');
      expect(records[1].receiptUrl, isNull);
    });

    test('parseFinanceOrdersHtml parses currency amounts and payment status', () {
      const html = '''
      <table id="table">
        <tr>
          <th>银行订单</th><th>订单日期</th><th>订单时间</th><th>交易银行</th>
          <th>订单金额</th><th>手续费</th><th>交易金额</th><th>支付成功</th><th>操作列</th>
        </tr>
        <tr>
          <td>ORD20260001</td>
          <td>2026-09-05</td>
          <td>10:15:30</td>
          <td>聚合支付(微信)</td>
          <td>￥1,200.00</td>
          <td>￥0.00</td>
          <td>￥1,200.00</td>
          <td>成功</td>
          <td>查看</td>
        </tr>
        <tr>
          <td>ORD20260002</td>
          <td>2026-09-04</td>
          <td>09:00:00</td>
          <td>中国银行</td>
          <td>￥500.50</td>
          <td>￥1.50</td>
          <td>￥502.00</td>
          <td>失败</td>
          <td>查看</td>
        </tr>
      </table>
      ''';

      final orders = parseFinanceOrdersHtml(html);
      expect(orders, hasLength(2));
      expect(orders[0].orderNo, 'ORD20260001');
      expect(orders[0].bankName, '聚合支付(微信)');
      expect(orders[0].orderAmount, 1200.0);
      expect(orders[0].feeAmount, 0.0);
      expect(orders[0].tradeAmount, 1200.0);
      expect(orders[0].paySuccess, isTrue);

      expect(orders[1].orderNo, 'ORD20260002');
      expect(orders[1].feeAmount, 1.5);
      expect(orders[1].tradeAmount, 502.0);
      expect(orders[1].paySuccess, isFalse);

      expect(parseFinanceOrdersHtml('<table><tr><td>bad</td></tr>'), isEmpty);
    });
  });

  group('FinanceSnapshot serialization & helpers', () {
    test('JSON round-trip preserves all fields and arrears helpers', () {
      final fetchedAt = DateTime.utc(2026, 12, 1, 8, 30);
      final snapshot = FinanceSnapshot(
        currentFees: const [
          FinanceFeeItem(
            period: '2026-2027学年',
            name: '学费',
            startDate: '2026-09-01',
            endDate: '2026-09-30',
            feeStatus: '正常',
            feeType: '学宿费',
            payableAmount: 5460.0,
            paidAmount: 460.0,
            arrearsAmount: 5000.0,
            payStatus: '未交清',
          ),
          FinanceFeeItem(
            period: '2025-2026学年',
            name: '住宿费',
            startDate: '2025-09-01',
            endDate: '2025-09-30',
            feeStatus: '正常',
            feeType: '学宿费',
            payableAmount: 1200.0,
            paidAmount: 1200.0,
            arrearsAmount: 0.0,
            payStatus: '已交清',
          ),
        ],
        receipts: const [
          FinanceReceiptRecord(
            billNo: 'BILL20260001',
            payDate: '2026-09-05',
            creator: '系统',
            electronicReceipt: '查看',
            receiptUrl:
                'https://cwcxsjf.xmu.edu.cn/wsyh/BillView.aspx?pid=FAKE01',
            note: '已开具',
          ),
        ],
        bankOrders: const [
          FinanceBankOrder(
            orderNo: 'ORD20260001',
            orderDate: '2026-09-05',
            orderTime: '10:00:00',
            bankName: '建设银行',
            orderAmount: 1200.0,
            feeAmount: 0.0,
            tradeAmount: 1200.0,
            paySuccess: true,
            payStatusText: '成功',
          ),
        ],
        partialWarnings: const ['交易流水读取失败'],
        fetchedAt: fetchedAt,
      );

      expect(snapshot.totalArrears, 5000.0);
      expect(snapshot.unpaidItems, hasLength(1));
      expect(snapshot.hasArrears, isTrue);

      final roundTripped = FinanceSnapshot.fromJson(snapshot.toJson());
      expect(roundTripped.totalArrears, 5000.0);
      expect(roundTripped.unpaidItems, hasLength(1));
      expect(roundTripped.receipts.single.receiptUrl, snapshot.receipts.single.receiptUrl);
      expect(roundTripped.bankOrders.single.orderNo, 'ORD20260001');
      expect(roundTripped.partialWarnings, ['交易流水读取失败']);
      expect(roundTripped.fetchedAt, fetchedAt);
    });
  });

  group('FinanceClient protocol & partial failure tolerance', () {
    test('upgrades http->https on allowlisted CAS hops and handles JS redirect', () async {
      final dio = Dio();
      final adapter = _FakeAdapter((options) {
        final url = options.uri.toString();
        if (url == 'https://cwcxsjf.xmu.edu.cn/wsyh/CasLogin.aspx') {
          return _textResponse(
            '',
            statusCode: 302,
            headers: {
              'location': [
                'http://ids.xmu.edu.cn/authserver/login?service=http://cwcxsjf.xmu.edu.cn/wsyh/CasLogin.aspx',
              ],
            },
          );
        }
        if (options.uri.host == 'ids.xmu.edu.cn') {
          return _textResponse(
            '',
            statusCode: 302,
            headers: {
              'location': [
                'http://cwcxsjf.xmu.edu.cn/wsyh/CasLogin.aspx?ticket=ST-FAKE',
              ],
            },
          );
        }
        if (url.contains('CasLogin.aspx?ticket=ST-FAKE')) {
          return _textResponse(
            "<script>window.location.href='main.aspx?ReferUrl=default'</script>",
          );
        }
        if (options.uri.path.endsWith('/main.aspx')) {
          return _textResponse('<html><title>校园缴费平台</title></html>');
        }
        if (options.uri.path.endsWith('/xmcx.aspx')) {
          return _textResponse(
            '<table id="table_xm"><tr><td>2026</td><td>学费</td><td>2026-09-01</td>'
            '<td>2026-09-30</td><td>正常</td><td>学宿费</td><td>￥100</td><td>￥0</td>'
            '<td>￥100</td><td>未交清</td></tr></table>',
          );
        }
        if (options.uri.path.endsWith('/jfxx.aspx')) {
          return _textResponse('Service unavailable', statusCode: 500);
        }
        if (options.uri.path.endsWith('/jyjl.aspx')) {
          return _textResponse(
            '<table id="table"><tr><td>ORD20260001</td><td>2026-09-01</td><td>08:00:00</td>'
            '<td>建行</td><td>￥100</td><td>￥0</td><td>￥100</td><td>成功</td><td>查看</td></tr></table>',
          );
        }
        return _textResponse('not found', statusCode: 404);
      });
      dio.httpClientAdapter = adapter;

      final client = FinanceClient(
        dio: dio,
        limiter: RateLimiter(minInterval: Duration.zero),
      );
      addTearDown(client.close);

      await client.connect(username: '20260000000001');
      final snapshot = await client.fetchSnapshot();

      // Every outbound request must have been upgraded to https.
      expect(adapter.requestedUris.every((u) => u.scheme == 'https'), isTrue);
      expect(snapshot.currentFees, hasLength(1));
      expect(snapshot.bankOrders, hasLength(1));
      expect(snapshot.receipts, isEmpty);
      expect(snapshot.partialWarnings, contains('已缴记录读取失败'));
    });
  });

  group('FinanceNotifier SWR behavior', () {
    const identity = (ownerId: 1, userId: 42, assistId: null);

    test('reads cached snapshot first and preserves cache on refresh failure', () async {
      final cachedAt = DateTime(2026, 12, 1, 9, 0);
      final cachedSnapshot = FinanceSnapshot(
        currentFees: const [
          FinanceFeeItem(
            period: '2026-2027学年',
            name: '学费',
            startDate: '2026-09-01',
            endDate: '2026-09-30',
            feeStatus: '正常',
            feeType: '学宿费',
            payableAmount: 5000,
            paidAmount: 0,
            arrearsAmount: 5000,
            payStatus: '未交清',
          ),
        ],
        fetchedAt: cachedAt,
      );

      SharedPreferences.setMockInitialValues({
        financeCacheKey(identity): jsonEncode({
          'snapshot': cachedSnapshot.toJson(),
          'fetchedAt': cachedAt.toIso8601String(),
        }),
      });

      var shouldFail = false;
      var now = DateTime(2026, 12, 1, 9, 10); // Fresh (within 30m window)
      final stub = _StubFinanceClient(
        onFetch: () async {
          if (shouldFail) {
            throw const FormatException('财务系统维护中');
          }
          return FinanceSnapshot(
            currentFees: const [],
            bankOrders: const [
              FinanceBankOrder(
                orderNo: 'ORD20260009',
                orderDate: '2026-12-01',
                orderTime: '09:05:00',
                bankName: '微信支付',
                orderAmount: 5000,
                feeAmount: 0,
                tradeAmount: 5000,
                paySuccess: true,
                payStatusText: '成功',
              ),
            ],
            fetchedAt: now,
          );
        },
      );

      final container = ProviderContainer(
        overrides: [
          browserIdentityProvider.overrideWithValue(identity),
          cacheClockProvider.overrideWithValue(() => now),
          financeClientFactoryProvider.overrideWithValue(() => stub),
          academicIdentityResolverProvider.overrideWithValue(
            (uid) async => AcademicIdentity(
              username: '20260000000001',
              isCurrent: () async => true,
            ),
          ),
        ],
      );
      addTearDown(container.dispose);

      // Fresh cache returns immediately without hitting remote.
      final initial = await container.read(financeProvider.future);
      expect(initial.totalArrears, 5000.0);
      expect(stub.fetchCalls, 0);

      // Manual refresh fails -> cached snapshot is preserved and warning is set.
      shouldFail = true;
      now = now.add(const Duration(minutes: 1));
      await container.read(financeProvider.notifier).refresh();

      final afterFail = container.read(financeProvider);
      expect(afterFail.hasValue, isTrue);
      expect(afterFail.value!.totalArrears, 5000.0);
      expect(container.read(financeProvider.notifier).warning, '财务系统维护中');

      // Subsequent manual refresh after throttle window succeeds and updates cache.
      shouldFail = false;
      now = now.add(const Duration(seconds: 20));
      await container.read(financeProvider.notifier).refresh();

      final afterSuccess = container.read(financeProvider);
      expect(afterSuccess.hasValue, isTrue);
      expect(afterSuccess.value!.totalArrears, 0.0);
      expect(afterSuccess.value!.bankOrders.single.orderNo, 'ORD20260009');
    });
  });
}
