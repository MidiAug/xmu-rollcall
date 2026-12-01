import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:xmu_rollcall/app/chrome.dart';
import 'package:xmu_rollcall/core/theme/app_tokens.dart';
import 'package:xmu_rollcall/features/browser/campus_website.dart';

import 'finance_providers.dart';

enum FinanceTab { unpaid, receipts, orders }

String _formatSyncStamp(DateTime? dt) {
  if (dt == null || dt.millisecondsSinceEpoch == 0) return '尚未同步';
  final local = dt.toLocal();
  final hh = local.hour.toString().padLeft(2, '0');
  final mm = local.minute.toString().padLeft(2, '0');
  return '更新于 $hh:$mm';
}

/// Read-only native Finance Billing («财务缴费») page.
class FinancePage extends ConsumerStatefulWidget {
  const FinancePage({super.key, this.initialTab = FinanceTab.unpaid});

  final FinanceTab initialTab;

  @override
  ConsumerState<FinancePage> createState() => _FinancePageState();
}

class _FinancePageState extends ConsumerState<FinancePage> {
  late FinanceTab _tab;

  @override
  void initState() {
    super.initState();
    _tab = widget.initialTab;
  }

  Future<void> _openOfficialPortal() => openCampusWebsite(
    context,
    title: '校园缴费平台',
    url: FinanceClient.portalUrl,
  );

  Future<void> _openReceipt(FinanceReceiptRecord record) {
    final target = record.receiptUrl;
    if (target == null || target.isEmpty) return Future<void>.value();
    final uri = Uri.tryParse(target);
    if (uri == null) return Future<void>.value();
    return openCampusWebsite(context, title: '电子票据', url: uri);
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(financeProvider);
    final notifier = ref.read(financeProvider.notifier);
    final canPop = Navigator.of(context).canPop();

    return PageScaffold(
      title: '财务缴费',
      onBack: canPop ? () => Navigator.of(context).maybePop() : null,
      trailing: AppRefreshButton(
        busy: notifier.updating,
        onRefresh: () => notifier.refresh(),
      ),
      child: AppPageViewport(
        maxWidth: AppLayout.workspaceMaxWidth,
        builder: (context, insets) => ListView(
          padding: insets + EdgeInsets.all(AppSpace.pageXOf(context)),
          children: [
            state.when(
              skipLoadingOnReload: state.hasValue,
              loading: () => const Padding(
                padding: EdgeInsets.symmetric(vertical: 64),
                child: Center(child: CircularProgressIndicator()),
              ),
              error: (error, _) => _buildErrorPanel(
                context,
                error is FormatException ? error.message : '暂时无法读取财务缴费信息',
                onRetry: () => notifier.refresh(afterMutation: true),
              ),
              data: (snapshot) => _buildContent(context, snapshot, notifier),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildErrorPanel(
    BuildContext context,
    String message, {
    required VoidCallback onRetry,
  }) {
    final palette = AppPalette.of(context);
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            message,
            style: Theme.of(
              context,
            ).textTheme.bodyMedium?.copyWith(color: palette.ink),
          ),
          const SizedBox(height: AppSpace.sm),
          Text(
            '缴费与电子票据操作可随时在官方缴费平台完成。',
            style: AppTypography.caption.copyWith(color: palette.muted),
          ),
          const SizedBox(height: AppSpace.md),
          Wrap(
            spacing: AppSpace.sm,
            runSpacing: AppSpace.sm,
            children: [
              AppButton(label: '重试', onPressed: onRetry),
              AppButton(
                label: '前往官方缴费平台',
                icon: AppIcons.externalLink,
                kind: AppButtonKind.secondary,
                onPressed: _openOfficialPortal,
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildContent(
    BuildContext context,
    FinanceSnapshot snapshot,
    FinanceNotifier notifier,
  ) {
    final palette = AppPalette.of(context);
    final warningText = [
      if (notifier.warning != null && notifier.warning!.isNotEmpty)
        notifier.warning!,
      ...snapshot.partialWarnings,
    ].join('，');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (warningText.isNotEmpty) ...[
          Panel(
            inset: true,
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpace.md,
              vertical: AppSpace.sm,
            ),
            child: Row(
              children: [
                Icon(AppIcons.info, size: 16, color: palette.warning),
                const SizedBox(width: AppSpace.sm),
                Expanded(
                  child: Text(
                    warningText,
                    style: AppTypography.caption.copyWith(color: palette.ink),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpace.md),
        ],
        _buildSummaryPanel(context, snapshot, notifier.fetchedAt),
        const SizedBox(height: AppSpace.md),
        AppSegmentedControl<FinanceTab>(
          value: _tab,
          expanded: true,
          trackOnTouch: true,
          onChanged: (next) => setState(() => _tab = next),
          segments: const [
            AppSegment(value: FinanceTab.unpaid, label: '待缴费用'),
            AppSegment(value: FinanceTab.receipts, label: '已缴记录'),
            AppSegment(value: FinanceTab.orders, label: '交易流水'),
          ],
        ),
        const SizedBox(height: AppSpace.md),
        switch (_tab) {
          FinanceTab.unpaid => _buildFeesSection(context, snapshot),
          FinanceTab.receipts => _buildReceiptsSection(context, snapshot),
          FinanceTab.orders => _buildOrdersSection(context, snapshot),
        },
      ],
    );
  }

  Widget _buildSummaryPanel(
    BuildContext context,
    FinanceSnapshot snapshot,
    DateTime? fetchedAt,
  ) {
    final palette = AppPalette.of(context);
    final unpaidCount = snapshot.unpaidItems.length;
    final orderCount = snapshot.bankOrders.length;

    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LayoutBuilder(
            builder: (context, bounds) {
              final narrow = bounds.maxWidth < 460;
              final metrics = [
                AppMetric(
                  label: '总欠费金额',
                  value: formatFinanceYuan(snapshot.totalArrears),
                  valueSize: narrow ? 20 : 24,
                  valueColor: snapshot.hasArrears
                      ? palette.danger
                      : palette.success,
                  inset: true,
                ),
                AppMetric(
                  label: '待缴项目数',
                  value: '$unpaidCount',
                  valueSize: narrow ? 20 : 24,
                  valueColor: unpaidCount > 0 ? palette.warning : palette.ink,
                  inset: true,
                ),
                AppMetric(
                  label: '历史订单数',
                  value: '$orderCount',
                  valueSize: narrow ? 20 : 24,
                  inset: true,
                ),
              ];
              if (narrow) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    metrics[0],
                    const SizedBox(height: AppSpace.sm),
                    Row(
                      children: [
                        Expanded(child: metrics[1]),
                        const SizedBox(width: AppSpace.sm),
                        Expanded(child: metrics[2]),
                      ],
                    ),
                  ],
                );
              }
              return Row(
                children: [
                  Expanded(child: metrics[0]),
                  const SizedBox(width: AppSpace.sm),
                  Expanded(child: metrics[1]),
                  const SizedBox(width: AppSpace.sm),
                  Expanded(child: metrics[2]),
                ],
              );
            },
          ),
          const SizedBox(height: AppSpace.md),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: AppSpace.sm,
            runSpacing: AppSpace.sm,
            children: [
              Text(
                _formatSyncStamp(fetchedAt ?? snapshot.fetchedAt),
                style: AppTypography.caption.copyWith(color: palette.muted),
              ),
              AppButton(
                label: '前往官方缴费平台',
                icon: AppIcons.externalLink,
                compact: true,
                kind: snapshot.hasArrears
                    ? AppButtonKind.primary
                    : AppButtonKind.secondary,
                onPressed: _openOfficialPortal,
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildFeesSection(BuildContext context, FinanceSnapshot snapshot) {
    final palette = AppPalette.of(context);
    if (snapshot.currentFees.isEmpty) {
      return Panel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const AppStatusBadge('当前无待缴项目', tone: AppStatusTone.success),
            const SizedBox(height: AppSpace.sm),
            Text(
              '当前学期应缴费用已结清，或暂无需要缴纳的账单。',
              style: Theme.of(
                context,
              ).textTheme.bodyMedium?.copyWith(color: palette.muted),
            ),
          ],
        ),
      );
    }

    final sorted = [...snapshot.currentFees]
      ..sort((a, b) {
        if (a.isUnpaid != b.isUnpaid) return a.isUnpaid ? -1 : 1;
        return b.period.compareTo(a.period);
      });

    return SettingsSection(
      header: '当前费用明细',
      padTop: false,
      hasLeading: false,
      children: [
        for (final item in sorted)
          SettingsRow(
            title: item.name.isNotEmpty ? item.name : '收费项目',
            truncateTitle: true,
            subtitleWidget: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (item.period.isNotEmpty || item.feeType.isNotEmpty)
                  AppTruncatedText(
                    [
                      if (item.period.isNotEmpty) item.period,
                      if (item.feeType.isNotEmpty) item.feeType,
                      if (item.startDate.isNotEmpty && item.endDate.isNotEmpty)
                        '${item.startDate} 至 ${item.endDate}',
                    ].join('  '),
                    style: AppTypography.caption.copyWith(color: palette.muted),
                  ),
                const SizedBox(height: 2),
                Wrap(
                  spacing: AppSpace.md,
                  runSpacing: 2,
                  children: [
                    Text(
                      '应缴 ${formatFinanceYuan(item.payableAmount)}',
                      style: AppTypography.caption.copyWith(
                        color: palette.muted,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    Text(
                      '实缴 ${formatFinanceYuan(item.paidAmount)}',
                      style: AppTypography.caption.copyWith(
                        color: palette.muted,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    if (item.isUnpaid)
                      Text(
                        '欠费 ${formatFinanceYuan(item.arrearsAmount)}',
                        style: AppTypography.caption.copyWith(
                          color: palette.danger,
                          fontWeight: FontWeight.w600,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                  ],
                ),
              ],
            ),
            trailing: AppStatusBadge(
              item.payStatus.isNotEmpty
                  ? item.payStatus
                  : (item.isUnpaid ? '待缴费' : '已交清'),
              tone: item.isUnpaid
                  ? AppStatusTone.warning
                  : AppStatusTone.success,
            ),
            onTap: item.isUnpaid ? _openOfficialPortal : null,
          ),
      ],
    );
  }

  Widget _buildReceiptsSection(BuildContext context, FinanceSnapshot snapshot) {
    final palette = AppPalette.of(context);
    if (snapshot.receipts.isEmpty) {
      return Panel(
        child: Text(
          '暂无已缴记录',
          style: Theme.of(
            context,
          ).textTheme.bodyMedium?.copyWith(color: palette.muted),
        ),
      );
    }

    return SettingsSection(
      header: '已交费信息',
      padTop: false,
      hasLeading: false,
      children: [
        for (final record in snapshot.receipts)
          SettingsRow(
            title: record.billNo.isNotEmpty ? '收费单号 ${record.billNo}' : '已缴账单',
            truncateTitle: true,
            subtitleWidget: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AppTruncatedText(
                  [
                    if (record.payDate.isNotEmpty) record.payDate,
                    if (record.creator.isNotEmpty) '制单人 ${record.creator}',
                  ].join('  '),
                  style: AppTypography.caption.copyWith(color: palette.muted),
                ),
                if (record.note.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  AppTruncatedText(
                    record.note,
                    style: AppTypography.caption.copyWith(color: palette.muted),
                  ),
                ],
              ],
            ),
            trailing: record.hasReceiptUrl
                ? AppButton(
                    label: '查看票据',
                    icon: AppIcons.externalLink,
                    kind: AppButtonKind.secondary,
                    inline: true,
                    onPressed: () => _openReceipt(record),
                  )
                : AppStatusBadge(
                    record.electronicReceipt.isNotEmpty
                        ? record.electronicReceipt
                        : '已记录',
                    tone: AppStatusTone.neutral,
                  ),
            onTap: record.hasReceiptUrl ? () => _openReceipt(record) : null,
          ),
      ],
    );
  }

  Widget _buildOrdersSection(BuildContext context, FinanceSnapshot snapshot) {
    final palette = AppPalette.of(context);
    if (snapshot.bankOrders.isEmpty) {
      return Panel(
        child: Text(
          '暂无银行交易流水',
          style: Theme.of(
            context,
          ).textTheme.bodyMedium?.copyWith(color: palette.muted),
        ),
      );
    }

    return SettingsSection(
      header: '银行交易记录',
      padTop: false,
      hasLeading: false,
      children: [
        for (final order in snapshot.bankOrders)
          SettingsRow(
            title: order.bankName.isNotEmpty ? order.bankName : '银行交易',
            truncateTitle: true,
            subtitleWidget: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AppTruncatedText(
                  '订单号 ${order.orderNo}',
                  style: AppTypography.caption.copyWith(color: palette.muted),
                ),
                const SizedBox(height: 2),
                AppTruncatedText(
                  [
                    '${order.orderDate} ${order.orderTime}'.trim(),
                    if (order.feeAmount > 0)
                      '手续费 ${formatFinanceYuan(order.feeAmount)}',
                  ].where((part) => part.isNotEmpty).join('  '),
                  style: AppTypography.caption.copyWith(color: palette.muted),
                ),
              ],
            ),
            trailing: Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  formatFinanceYuan(order.displayAmount),
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                    color: palette.ink,
                    fontWeight: FontWeight.w600,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                const SizedBox(height: 4),
                AppStatusBadge(
                  order.paySuccess
                      ? '支付成功'
                      : (order.payStatusText.isNotEmpty
                            ? order.payStatusText
                            : '未完成'),
                  tone: order.paySuccess
                      ? AppStatusTone.success
                      : AppStatusTone.danger,
                ),
              ],
            ),
          ),
      ],
    );
  }
}
