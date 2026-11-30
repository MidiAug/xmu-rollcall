import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:xmu_rollcall/app/app_page_routes.dart';
import 'package:xmu_rollcall/app/app_settings_glyph.dart';
import 'package:xmu_rollcall/app/chrome.dart';
import 'package:xmu_rollcall/core/theme/app_tokens.dart';
import 'package:xmu_rollcall/features/browser/browser_session.dart';
import 'package:xmu_rollcall/features/campus_card/campus_card_detail_page.dart';
import 'package:xmu_rollcall/features/campus_card/campus_card_providers.dart';
import 'package:xmu_rollcall/features/campus_card/campus_card_records.dart';
import 'package:xmu_rollcall/features/campus_card/campus_card_forms.dart';
import 'package:xmu_rollcall/features/campus_card/campus_card_power_page.dart';
import 'package:xmu_rollcall/features/campus_card/campus_card_cashier.dart';
import 'package:xmu_rollcall/features/campus_card/electricity_provider.dart';

class LifeServicesPage extends ConsumerWidget {
  const LifeServicesPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final identity = ref.watch(browserIdentityProvider);
    final info = identity.userId == null
        ? null
        : ref.watch(campusCardInfoProvider);
    final notifier = identity.userId == null
        ? null
        : ref.read(campusCardInfoProvider.notifier);
    void open(Widget page) => AppPageRoutes.push<void>(context, page);
    final electricity = identity.userId == null
        ? null
        : ref.watch(electricityProvider);
    final readings = electricity?.valueOrNull;
    final personal = readings?[CardElectricRoomKind.personal];
    final shared = readings?[CardElectricRoomKind.shared];
    final palette = AppPalette.of(context);
    final canPay = campusCardCanPayOn(Theme.of(context).platform);
    final desktop = !AppDensity.isTouch(context);

    Widget buildCardHero(CampusCardInfo card) => AppGlassSurface(
      hero: true,
      blur: 0,
      opacity: 1,
      padding: EdgeInsets.all(desktop ? AppSpace.lg : AppSpace.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text('校园卡余额', style: TextStyle(color: palette.muted)),
              const Spacer(),
              if (card.lost)
                const AppStatusBadge('已挂失', tone: AppStatusTone.danger),
              if (card.frozen)
                const AppStatusBadge('已冻结', tone: AppStatusTone.warning),
            ],
          ),
          const SizedBox(height: AppSpace.sm),
          Text(
            '¥${card.balanceYuan.toStringAsFixed(2)}',
            style: Theme.of(context).textTheme.headlineLarge?.copyWith(
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          if (notifier!.fetchedAt != null)
            Padding(
              padding: const EdgeInsets.only(top: AppSpace.xs),
              child: Text(
                '上次核对 ${notifier.fetchedAt!.toLocal().toString().substring(0, 16)}',
                style: AppTypography.caption.copyWith(color: palette.muted),
              ),
            ),
          if (card.unsettledCents != 0)
            Padding(
              padding: const EdgeInsets.only(top: AppSpace.xs),
              child: Text(
                '待领取 ¥${(card.unsettledCents / 100).toStringAsFixed(2)}',
                style: TextStyle(color: palette.muted),
              ),
            ),
          if (!desktop) ...[
            const SizedBox(height: AppSpace.lg),
            Wrap(
              spacing: AppSpace.lg,
              runSpacing: AppSpace.sm,
              children: [
                AppMetric(
                  label: '个人房间电费',
                  value: personal == null
                      ? '—'
                      : '¥${personal.balance.toStringAsFixed(2)}',
                ),
                if (shared != null)
                  AppMetric(
                    label: '公共房间电费',
                    value: '¥${shared.balance.toStringAsFixed(2)}',
                  ),
              ],
            ),
          ],
          const SizedBox(height: AppSpace.lg),
          Row(
            children: [
              AppButton(
                label: '充值',
                icon: AppIcons.add,
                compact: desktop,
                onPressed: canPay
                    ? () => open(const CampusCardPaymentPage())
                    : null,
              ),
              if (!canPay) ...[
                const SizedBox(width: AppSpace.md),
                Text(
                  '请在手机端充值',
                  style: AppTypography.caption.copyWith(color: palette.muted),
                ),
              ],
            ],
          ),
        ],
      ),
    );

    Widget buildElectricBento() => Panel(
      lifted: true,
      outlined: true,
      padding: const EdgeInsets.all(AppSpace.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text('宿舍电费', style: TextStyle(color: palette.muted)),
              const Spacer(),
              AppButton(
                label: '管理宿舍',
                compact: true,
                kind: AppButtonKind.quiet,
                onPressed: () => open(const CampusCardPowerPage()),
              ),
            ],
          ),
          const SizedBox(height: AppSpace.sm),
          Wrap(
            spacing: AppSpace.xl,
            runSpacing: AppSpace.sm,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  AppMetric(
                    label: '个人房间电费',
                    value: personal == null
                        ? '—'
                        : '¥${personal.balance.toStringAsFixed(2)}',
                    valueSize: 26,
                  ),
                  if (personal != null)
                    Text(
                      '${personal.kwh.toStringAsFixed(2)} kWh',
                      style: AppTypography.caption.copyWith(
                        color: palette.muted,
                      ),
                    ),
                ],
              ),
              if (shared != null)
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    AppMetric(
                      label: '公共房间电费',
                      value: '¥${shared.balance.toStringAsFixed(2)}',
                      valueSize: 26,
                    ),
                    Text(
                      '${shared.kwh.toStringAsFixed(2)} kWh',
                      style: AppTypography.caption.copyWith(
                        color: palette.muted,
                      ),
                    ),
                  ],
                ),
            ],
          ),
          if (personal == null)
            Padding(
              padding: const EdgeInsets.only(top: AppSpace.md),
              child: Text(
                '选择宿舍后将自动查询余额与余量',
                style: AppTypography.caption.copyWith(color: palette.muted),
              ),
            ),
        ],
      ),
    );

    final cardSection = SettingsSection(
      header: '校园卡',
      padTop: !desktop,
      children: [
        SettingsRow(
          title: '使用记录',
          leading: const AppSettingsGlyph(AppSettingsGlyphKind.clock),
          trailing: const Icon(AppIcons.right, size: 14),
          onTap: () => open(
            const CampusCardRecordsPage(kind: CardRecordKind.transactions),
          ),
        ),
        SettingsRow(
          title: '我的账单',
          leading: const AppSettingsGlyph(AppSettingsGlyphKind.fileText),
          trailing: const Icon(AppIcons.right, size: 14),
          onTap: () => open(const CampusCardBillsPage()),
        ),
        SettingsRow(
          title: '免费米饭账单',
          leading: const AppSettingsGlyph(AppSettingsGlyphKind.fileText),
          trailing: const Icon(AppIcons.right, size: 14),
          onTap: () =>
              open(const CampusCardRecordsPage(kind: CardRecordKind.rice)),
        ),
        SettingsRow(
          title: '卡片详情',
          leading: const AppSettingsGlyph(AppSettingsGlyphKind.info),
          trailing: const Icon(AppIcons.right, size: 14),
          onTap: () => open(const CampusCardDetailPage()),
        ),
      ],
    );

    final dormSection = SettingsSection(
      header: '宿舍',
      padTop: !desktop,
      children: [
        SettingsRow(
          title: '电费缴费',
          leading: const AppSettingsGlyph(AppSettingsGlyphKind.power),
          trailing: const Icon(AppIcons.right, size: 14),
          onTap: () => open(const CampusCardPowerPage()),
        ),
      ],
    );

    final securitySection = SettingsSection(
      header: '账户管理',
      children: [
        SettingsRow(
          title: '修改查询密码',
          leading: const AppSettingsGlyph(AppSettingsGlyphKind.shieldCheck),
          trailing: const Icon(AppIcons.right, size: 14),
          onTap: () => open(const CampusCardSecurityPage()),
        ),
        SettingsRow(
          title: '卡片挂失',
          leading: const AppSettingsGlyph(AppSettingsGlyphKind.shieldCheck),
          trailing: const Icon(AppIcons.right, size: 14),
          onTap: () => open(const CampusCardSecurityPage(lost: true)),
        ),
      ],
    );

    return SubpageScaffold(
      title: '生活服务',
      actions: [
        if (notifier != null)
          AppRefreshButton(
            busy: notifier.updating,
            onRefresh: () async {
              await Future.wait([
                notifier.refresh(),
                ref.read(electricityProvider.notifier).refresh(),
              ]);
            },
          ),
      ],
      body: identity.userId == null
          ? const EmptyHint(icon: AppIcons.person, title: '请先登录')
          : AppPageViewport(
              maxWidth: desktop
                  ? AppLayout.workspaceMaxWidth
                  : AppLayout.readingMaxWidth,
              builder: (context, insets) => ListView(
                padding: insets + EdgeInsets.all(AppSpace.pageXOf(context)),
                children: [
                  info!.when(
                    skipLoadingOnReload: info.hasValue,
                    loading: () =>
                        const Center(child: CircularProgressIndicator()),
                    error: (e, _) => Panel(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('暂时无法读取校园卡'),
                          const SizedBox(height: AppSpace.sm),
                          Text(
                            e is FormatException ? e.message : '请检查网络后重试',
                            style: TextStyle(color: palette.muted),
                          ),
                          const SizedBox(height: AppSpace.md),
                          AppButton(
                            label: '重试',
                            onPressed: () => notifier!.refresh(),
                          ),
                        ],
                      ),
                    ),
                    data: (card) => desktop
                        ? IntrinsicHeight(
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Expanded(child: buildCardHero(card)),
                                const SizedBox(width: AppSpace.md),
                                Expanded(child: buildElectricBento()),
                              ],
                            ),
                          )
                        : buildCardHero(card),
                  ),
                  if (notifier!.warning != null)
                    Padding(
                      padding: const EdgeInsets.only(top: AppSpace.sm),
                      child: Text(
                        '${notifier.warning}${info.valueOrNull == null ? '' : '，显示上次数据'}',
                        style: TextStyle(color: palette.muted),
                      ),
                    ),
                  if (desktop) ...[
                    const SizedBox(height: AppSpace.xl),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(child: cardSection),
                        const SizedBox(width: AppSpace.lg),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [dormSection, securitySection],
                          ),
                        ),
                      ],
                    ),
                  ] else ...[
                    cardSection,
                    dormSection,
                    securitySection,
                  ],
                ],
              ),
            ),
    );
  }
}

/// Directory summaries only restore native cached data; they do not start a
/// second account request just because the tools directory is visible.
class LifeServiceBalancesTrailing extends ConsumerWidget {
  const LifeServiceBalancesTrailing({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final snapshot = ref.watch(campusCardCachedInfoProvider);
    final card = snapshot.valueOrNull;
    final electricity = ref.watch(cachedElectricityProvider);
    final personal = electricity.valueOrNull?[CardElectricRoomKind.personal];
    final p = AppPalette.of(context);
    final labelStyle = AppTypography.caption.copyWith(
      fontSize: 10.5,
      height: 1.15,
      color: p.subtle,
    );
    final valueStyle = AppTypography.caption.copyWith(
      fontSize: 14,
      height: 1.1,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    Widget metric(String label, String? value, {bool primary = false}) => Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Text(
          value ?? '—',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: valueStyle.copyWith(
            color: value == null
                ? p.subtle
                : (primary ? p.ink : p.inkBody),
            fontWeight: value == null
                ? FontWeight.w400
                : (primary ? FontWeight.w600 : FontWeight.w500),
          ),
        ),
        const SizedBox(height: 2),
        Text(label, style: labelStyle),
      ],
    );
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        metric(
          '校园卡',
          card == null ? null : '¥${card.balanceYuan.toStringAsFixed(2)}',
          primary: true,
        ),
        Container(
          width: 1,
          height: 22,
          margin: const EdgeInsets.symmetric(horizontal: 10),
          color: p.border.withValues(alpha: .7),
        ),
        metric(
          '电费',
          personal == null ? null : '¥${personal.balance.toStringAsFixed(2)}',
        ),
      ],
    );
  }
}
