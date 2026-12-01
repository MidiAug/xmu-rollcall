import 'package:cookie_jar/cookie_jar.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xmu_rollcall/core/network/rate_limiter.dart';
import 'package:xmu_rollcall/core/theme/app_theme.dart';
import 'package:xmu_rollcall/features/academic/academic_access.dart';
import 'package:xmu_rollcall/features/academic/academic_identity.dart';
import 'package:xmu_rollcall/features/browser/browser_session.dart';
import 'package:xmu_rollcall/features/finance/finance_page.dart';
import 'package:xmu_rollcall/features/finance/finance_providers.dart';

class _WidgetStubFinanceClient extends FinanceClient {
  _WidgetStubFinanceClient({required this.onFetch})
    : super(limiter: RateLimiter(minInterval: Duration.zero));

  final Future<FinanceSnapshot> Function() onFetch;

  @override
  Future<void> connect({
    required String username,
    String? password,
    CookieJar? sso,
  }) async {}

  @override
  Future<FinanceSnapshot> fetchSnapshot() => onFetch();
}

void main() {
  Future<void> pumpFinancePage(
    WidgetTester tester,
    FinanceClient client, {
    double width = 1024,
  }) async {
    tester.view.physicalSize = Size(width, 840);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    SharedPreferences.setMockInitialValues({});

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          browserIdentityProvider.overrideWithValue((
            ownerId: 1,
            userId: 1,
            assistId: null,
          )),
          financeClientFactoryProvider.overrideWithValue(() => client),
          academicIdentityResolverProvider.overrideWithValue(
            (uid) async => AcademicIdentity(
              username: '20260000000001',
              isCurrent: () async => true,
            ),
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.light().copyWith(
            platform: width < 500
                ? TargetPlatform.android
                : TargetPlatform.windows,
          ),
          home: const FinancePage(),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('renders summary metrics and switches across all 3 tabs', (
    tester,
  ) async {
    final snapshot = FinanceSnapshot(
      currentFees: const [
        FinanceFeeItem(
          period: '2026-2027学年',
          name: '本科学费',
          startDate: '2026-09-01',
          endDate: '2026-09-30',
          feeStatus: '正常收费',
          feeType: '学宿费',
          payableAmount: 5460,
          paidAmount: 0,
          arrearsAmount: 5460,
          payStatus: '未交清',
        ),
      ],
      receipts: const [
        FinanceReceiptRecord(
          billNo: 'BILL20260001',
          payDate: '2026-09-05',
          creator: '系统自动',
          electronicReceipt: '电子票据',
          receiptUrl:
              'https://cwcxsjf.xmu.edu.cn/wsyh/BillView.aspx?pid=FAKE001',
          note: '已开具电子票据',
        ),
      ],
      bankOrders: const [
        FinanceBankOrder(
          orderNo: 'ORD20260001',
          orderDate: '2026-09-05',
          orderTime: '10:15:30',
          bankName: '聚合支付',
          orderAmount: 1200,
          feeAmount: 0,
          tradeAmount: 1200,
          paySuccess: true,
          payStatusText: '成功',
        ),
      ],
      fetchedAt: DateTime(2026, 12, 1, 9, 30),
    );

    await pumpFinancePage(
      tester,
      _WidgetStubFinanceClient(onFetch: () async => snapshot),
    );

    expect(find.text('财务缴费'), findsOneWidget);
    expect(find.text('总欠费金额'), findsOneWidget);
    expect(find.text('¥5,460.00'), findsOneWidget);
    expect(find.text('待缴项目数'), findsOneWidget);
    expect(find.text('历史订单数'), findsOneWidget);
    expect(find.text('前往官方缴费平台'), findsOneWidget);
    expect(find.text('本科学费'), findsOneWidget);

    await tester.tap(find.text('已缴记录'));
    await tester.pumpAndSettle();
    expect(find.text('收费单号 BILL20260001'), findsOneWidget);
    expect(find.text('查看票据'), findsOneWidget);

    await tester.tap(find.text('交易流水'));
    await tester.pumpAndSettle();
    expect(find.text('聚合支付'), findsOneWidget);
    expect(find.text('订单号 ORD20260001'), findsOneWidget);
    expect(find.text('支付成功'), findsOneWidget);

    expect(tester.takeException(), isNull);
  });

  testWidgets('displays empty states cleanly on narrow viewport', (
    tester,
  ) async {
    final emptySnapshot = FinanceSnapshot(
      fetchedAt: DateTime(2026, 12, 1, 9, 30),
    );

    await pumpFinancePage(
      tester,
      _WidgetStubFinanceClient(onFetch: () async => emptySnapshot),
      width: 390,
    );

    expect(find.text('当前无待缴项目'), findsOneWidget);
    expect(find.text('¥0.00'), findsOneWidget);

    await tester.tap(find.text('已缴记录'));
    await tester.pumpAndSettle();
    expect(find.text('暂无已缴记录'), findsOneWidget);

    await tester.tap(find.text('交易流水'));
    await tester.pumpAndSettle();
    expect(find.text('暂无银行交易流水'), findsOneWidget);

    expect(tester.takeException(), isNull);
  });

  testWidgets('recovers from initial load error on retry', (tester) async {
    var shouldFail = true;
    await pumpFinancePage(
      tester,
      _WidgetStubFinanceClient(
        onFetch: () async {
          if (shouldFail) {
            throw const FormatException('财务缴费平台连接失败');
          }
          return FinanceSnapshot(
            currentFees: const [],
            fetchedAt: DateTime(2026, 12, 1, 10, 0),
          );
        },
      ),
    );

    expect(find.text('财务缴费平台连接失败'), findsOneWidget);
    expect(find.text('重试'), findsOneWidget);
    expect(find.text('前往官方缴费平台'), findsOneWidget);

    shouldFail = false;
    await tester.tap(find.text('重试'));
    await tester.pumpAndSettle();

    expect(find.text('当前无待缴项目'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
