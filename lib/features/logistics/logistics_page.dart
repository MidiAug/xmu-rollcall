import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:xmu_rollcall/app/app_dialogs.dart';
import 'package:xmu_rollcall/app/app_page_routes.dart';
import 'package:xmu_rollcall/app/app_service_symbol.dart';
import 'package:xmu_rollcall/app/chrome.dart';
import 'package:xmu_rollcall/core/theme/app_tokens.dart';
import 'package:xmu_rollcall/features/browser/browser_session.dart';
import 'logistics_form_widgets.dart';
import 'logistics_forms.dart';
import 'logistics_provider.dart';
import 'logistics_records.dart';

enum _RepairFilter {
  all('全部'),
  active('处理中'),
  pendingEval('待评价'),
  completed('已完工');

  const _RepairFilter(this.label);
  final String label;

  bool matches(LogisticsRepair repair) => switch (this) {
    _RepairFilter.all => true,
    _RepairFilter.active => !repair.completed,
    _RepairFilter.pendingEval => repair.completed && !repair.evaluated,
    _RepairFilter.completed => repair.completed && repair.evaluated,
  };
}

class LogisticsPage extends ConsumerStatefulWidget {
  const LogisticsPage({super.key, this.embedded = false});

  final bool embedded;

  @override
  ConsumerState<LogisticsPage> createState() => _LogisticsPageState();
}

class _LogisticsPageState extends ConsumerState<LogisticsPage> {
  _RepairFilter _filter = _RepairFilter.all;

  @override
  Widget build(BuildContext context) {
    final identity = ref.watch(browserIdentityProvider);
    final data = identity.userId == null ? null : ref.watch(logisticsProvider);
    final notifier = identity.userId == null
        ? null
        : ref.read(logisticsProvider.notifier);

    Future<void> openForm({
      required String title,
      required WidgetBuilder builder,
    }) async {
      final changed = await showAppAdaptiveModal<bool>(
        context: context,
        title: title,
        desktopMaxWidth: 580,
        expandBody: true,
        builder: builder,
      );
      if (context.mounted && changed == true) {
        await ref.read(logisticsProvider.notifier).afterMutation();
      }
    }

    final p = AppPalette.of(context);
    final desktop = !AppDensity.isTouch(context);

    Widget quickActionBar({required int unreadCount}) => desktop
        ? Wrap(
            spacing: AppSpace.sm,
            runSpacing: AppSpace.sm,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              AppButton(
                label: '我要报修',
                icon: AppIcons.add,
                compact: true,
                onPressed: () => openForm(
                  title: '我要报修',
                  builder: (_) => const LogisticsRepairForm(embedded: true),
                ),
              ),
              AppButton(
                label: '意见反馈',
                kind: AppButtonKind.secondary,
                compact: true,
                onPressed: () => openForm(
                  title: '意见反馈',
                  builder: (_) => const LogisticsFeedbackForm(embedded: true),
                ),
              ),
              AppButton(
                label: '全部消息',
                kind: AppButtonKind.quiet,
                compact: true,
                onPressed: () => AppPageRoutes.push<void>(
                  context,
                  const LogisticsMessagesPage(),
                ),
              ),
              AppButton(
                label: '我的反馈',
                kind: AppButtonKind.quiet,
                compact: true,
                onPressed: () => AppPageRoutes.push<void>(
                  context,
                  const LogisticsFeedbackPage(),
                ),
              ),
            ],
          )
        : Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: AppButton(
                      label: '我要报修',
                      icon: AppIcons.add,
                      onPressed: () => openForm(
                        title: '我要报修',
                        builder: (_) =>
                            const LogisticsRepairForm(embedded: true),
                      ),
                    ),
                  ),
                  const SizedBox(width: AppSpace.sm),
                  Expanded(
                    child: AppButton(
                      label: '意见反馈',
                      kind: AppButtonKind.secondary,
                      onPressed: () => openForm(
                        title: '意见反馈',
                        builder: (_) =>
                            const LogisticsFeedbackForm(embedded: true),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppSpace.xs),
              Row(
                children: [
                  Expanded(
                    child: AppButton(
                      label: '全部消息',
                      kind: AppButtonKind.quiet,
                      compact: true,
                      onPressed: () => AppPageRoutes.push<void>(
                        context,
                        const LogisticsMessagesPage(),
                      ),
                    ),
                  ),
                  const SizedBox(width: AppSpace.sm),
                  Expanded(
                    child: AppButton(
                      label: '我的反馈',
                      kind: AppButtonKind.quiet,
                      compact: true,
                      onPressed: () => AppPageRoutes.push<void>(
                        context,
                        const LogisticsFeedbackPage(),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          );

    final refreshAction = notifier != null
        ? AppRefreshButton(
            tooltip: '更新报修与消息',
            busy: notifier.updating,
            onRefresh: () => notifier.refresh(),
          )
        : null;
    final body = identity.userId == null
        ? const EmptyHint(
            icon: AppIcons.person,
            title: '请先登录',
            detail: '查看本人的报修与后勤消息',
          )
        : AppPageViewport(
            maxWidth: desktop
                ? AppLayout.workspaceMaxWidth
                : AppLayout.readingMaxWidth,
            builder: (context, insets) => LayoutBuilder(
              builder: (context, bounds) {
                final wide = desktop && bounds.maxWidth >= 820;
                final narrow = bounds.maxWidth < 360;
                return ListView(
                  padding: insets + EdgeInsets.all(AppSpace.pageXOf(context)),
                  children: [
                    if (widget.embedded && refreshAction != null) ...[
                      Align(
                        alignment: Alignment.centerRight,
                        child: refreshAction,
                      ),
                      const SizedBox(height: AppSpace.xs),
                    ],
                      data!.when(
                        skipLoadingOnReload: data.hasValue,
                        loading: () => Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            quickActionBar(unreadCount: 0),
                            const Padding(
                              padding: EdgeInsets.all(AppSpace.xxl),
                              child: Center(child: CircularProgressIndicator()),
                            ),
                          ],
                        ),
                        error: (error, _) => Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            quickActionBar(unreadCount: 0),
                            const SizedBox(height: AppSpace.lg),
                            Panel(
                              lifted: true,
                              outlined: true,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '暂时无法读取后勤数据',
                                    style: AppTypography.sectionTitle.copyWith(
                                      color: p.ink,
                                    ),
                                  ),
                                  const SizedBox(height: AppSpace.xs),
                                  Text(
                                    error is FormatException
                                        ? error.message
                                        : '请稍后重试，或重新登录所选账号',
                                    style: AppTypography.body.copyWith(
                                      color: p.muted,
                                    ),
                                  ),
                                  const SizedBox(height: AppSpace.md),
                                  AppButton(
                                    label: '重试',
                                    kind: AppButtonKind.secondary,
                                    compact: desktop,
                                    onPressed: () => notifier!.refresh(),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        data: (snapshot) {
                          final activeCount = snapshot.repairs
                              .where((r) => !r.completed)
                              .length;
                          final pendingEvalCount = snapshot.repairs
                              .where((r) => r.completed && !r.evaluated)
                              .length;
                          final unreadCount = snapshot.messages
                              .where((m) => m.unread)
                              .length;
                          final stale =
                              DateTime.now().difference(snapshot.fetchedAt) >=
                              const Duration(minutes: 5);
                          final filteredRepairs = snapshot.repairs
                              .where(_filter.matches)
                              .toList();

                          final heroHeadline = pendingEvalCount > 0
                              ? '有 $pendingEvalCount 条报修待评价'
                              : activeCount > 0
                              ? '$activeCount 条报修正在处理'
                              : snapshot.total > 0
                              ? '报修均已处理完成'
                              : '校园后勤服务';
                          final heroSubtitle = notifier!.warning != null
                              ? '${notifier.warning}，显示上次读取的数据'
                              : stale
                              ? '上次更新 ${_date(snapshot.fetchedAt)}'
                              : unreadCount > 0
                              ? '$unreadCount 条未读后勤消息'
                              : '在线报修、进度追踪与意见反馈';

                          final heroCard = AppGlassSurface(
                            hero: true,
                            blur: 0,
                            opacity: 1,
                            padding: EdgeInsets.all(
                              narrow
                                  ? AppSpace.md
                                  : desktop
                                  ? AppSpace.lg
                                  : AppSpace.md,
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  crossAxisAlignment: CrossAxisAlignment.center,
                                  children: [
                                    AppServiceSymbol(
                                      icon: AppIcons.serviceLogistics,
                                      tone: AppServiceTone.amber,
                                      size: narrow ? 38 : 42,
                                    ),
                                    const SizedBox(width: AppSpace.sm),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            heroHeadline,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: AppTypography.sectionTitle
                                                .copyWith(
                                                  fontSize: narrow ? 15.5 : 17,
                                                  color: p.ink,
                                                ),
                                          ),
                                          const SizedBox(height: 2),
                                          Text(
                                            heroSubtitle,
                                            maxLines: 2,
                                            overflow: TextOverflow.ellipsis,
                                            style: AppTypography.caption
                                                .copyWith(color: p.muted),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: AppSpace.md),
                                Row(
                                  children: [
                                    Expanded(
                                      child: _LogisticsMetricTile(
                                        label: '处理中',
                                        value: '$activeCount',
                                        compact: narrow,
                                        valueColor: activeCount > 0
                                            ? p.dataAccent
                                            : p.ink,
                                      ),
                                    ),
                                    SizedBox(
                                      width: narrow ? AppSpace.xs : AppSpace.sm,
                                    ),
                                    Expanded(
                                      child: _LogisticsMetricTile(
                                        label: '待我评价',
                                        value: '$pendingEvalCount',
                                        compact: narrow,
                                        valueColor: pendingEvalCount > 0
                                            ? p.warning
                                            : p.ink,
                                      ),
                                    ),
                                    SizedBox(
                                      width: narrow ? AppSpace.xs : AppSpace.sm,
                                    ),
                                    Expanded(
                                      child: _LogisticsMetricTile(
                                        label: '总报修',
                                        value: '${snapshot.total}',
                                        compact: narrow,
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: AppSpace.md),
                                quickActionBar(unreadCount: unreadCount),
                              ],
                            ),
                          );

                          final repairsSection = Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Padding(
                                padding: const EdgeInsets.only(
                                  bottom: AppSpace.sm,
                                ),
                                child: ConstrainedBox(
                                  constraints: const BoxConstraints(
                                    minHeight: 36,
                                  ),
                                  child: Wrap(
                                    spacing: AppSpace.sm,
                                    runSpacing: AppSpace.xs,
                                    alignment: WrapAlignment.spaceBetween,
                                    crossAxisAlignment:
                                        WrapCrossAlignment.center,
                                    children: [
                                    Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Text(
                                          '我的报修',
                                          style: AppTypography.sectionTitle
                                              .copyWith(color: p.ink),
                                        ),
                                        if (snapshot.total > 0) ...[
                                          const SizedBox(width: AppSpace.xs),
                                          Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 8,
                                              vertical: 2,
                                            ),
                                            decoration: BoxDecoration(
                                              color: p.pillMuted,
                                              borderRadius:
                                                  BorderRadius.circular(99),
                                            ),
                                            child: Text(
                                              snapshot.repairs.length <
                                                      snapshot.total
                                                  ? '${snapshot.repairs.length}/${snapshot.total}'
                                                  : '${snapshot.total}',
                                              style: AppTypography.caption
                                                  .copyWith(
                                                    color: p.muted,
                                                    fontWeight: FontWeight.w600,
                                                    fontFeatures: const [
                                                      FontFeature.tabularFigures(),
                                                    ],
                                                  ),
                                            ),
                                          ),
                                        ],
                                      ],
                                    ),
                                    if (snapshot.repairs.length > 1)
                                      AppSegmentedControl<_RepairFilter>(
                                        compact: true,
                                        trackOnTouch: true,
                                        value: _filter,
                                        onChanged: (next) =>
                                            setState(() => _filter = next),
                                        segments: [
                                          for (final f in _RepairFilter.values)
                                            AppSegment(
                                              value: f,
                                              label: f.label,
                                            ),
                                        ],
                                      ),
                                  ],
                                ),
                              ),
                              ),
                              SettingsSection(
                                padTop: false,
                                hasLeading: filteredRepairs.isNotEmpty,
                                dividerIndent: filteredRepairs.isNotEmpty
                                    ? 46
                                    : null,
                                children: [
                                  if (snapshot.repairs.isEmpty)
                                    const SettingsRow(
                                      title: '暂无报修记录',
                                      subtitle: '点击上方「我要报修」提交新工单',
                                    )
                                  else if (filteredRepairs.isEmpty)
                                    SettingsRow(
                                      title: '当前筛选下无报修',
                                      trailing: AppButton(
                                        label: '查看全部',
                                        kind: AppButtonKind.quiet,
                                        compact: true,
                                        onPressed: () => setState(
                                          () => _filter = _RepairFilter.all,
                                        ),
                                      ),
                                    ),
                                  for (final repair in filteredRepairs)
                                    SettingsRow(
                                      key: ValueKey('repair-${repair.id}'),
                                      leading: _RepairStatusGlyph(
                                        repair: repair,
                                      ),
                                      leadingSize: 34,
                                      title: repair.projectTitle,
                                      truncateTitle: true,
                                      subtitleWidget: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            repair.content,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: AppTypography.body.copyWith(
                                              fontSize: 13,
                                              color: p.muted,
                                              height: 1.4,
                                            ),
                                          ),
                                          const SizedBox(height: 4),
                                          Row(
                                            children: [
                                              Icon(
                                                AppIcons.location,
                                                size: 12,
                                                color: p.subtle,
                                              ),
                                              const SizedBox(width: 4),
                                              Expanded(
                                                child: Text(
                                                  repair.areaLabel,
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: AppTypography.caption
                                                      .copyWith(
                                                        color: p.subtle,
                                                      ),
                                                ),
                                              ),
                                              if (!narrow &&
                                                  repair.logs.isNotEmpty &&
                                                  repair
                                                      .logs
                                                      .first
                                                      .time
                                                      .isNotEmpty) ...[
                                                const SizedBox(
                                                  width: AppSpace.xs,
                                                ),
                                                Text(
                                                  _shortTime(
                                                    repair.logs.first.time,
                                                  ),
                                                  style: AppTypography.caption
                                                      .copyWith(
                                                        color: p.subtle,
                                                        fontFeatures: const [
                                                          FontFeature.tabularFigures(),
                                                        ],
                                                      ),
                                                ),
                                              ],
                                            ],
                                          ),
                                        ],
                                      ),
                                      trailing: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          AppStatusBadge(
                                            repair.status,
                                            tone: _repairTone(repair),
                                          ),
                                          const SizedBox(width: AppSpace.xs),
                                          const Icon(AppIcons.right, size: 14),
                                        ],
                                      ),
                                      onTap: () => AppPageRoutes.push(
                                        context,
                                        LogisticsRepairPage(repair: repair),
                                      ),
                                    ),
                                ],
                              ),
                              if (snapshot.repairs.length < snapshot.total)
                                Padding(
                                  padding: const EdgeInsets.only(
                                    top: AppSpace.sm,
                                  ),
                                  child: Align(
                                    alignment: Alignment.center,
                                    child: AppButton(
                                      label: '加载更多报修',
                                      kind: AppButtonKind.quiet,
                                      busy: notifier.updating,
                                      onPressed: () =>
                                          notifier.refresh(more: true),
                                    ),
                                  ),
                                ),
                            ],
                          );

                          final messagesSection = Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Padding(
                                padding: const EdgeInsets.only(
                                  bottom: AppSpace.sm,
                                ),
                                child: ConstrainedBox(
                                  constraints: const BoxConstraints(
                                    minHeight: 36,
                                  ),
                                  child: Row(
                                    children: [
                                      Text(
                                        '最近消息',
                                        style: AppTypography.sectionTitle
                                            .copyWith(color: p.ink),
                                      ),
                                      if (unreadCount > 0) ...[
                                        const SizedBox(width: AppSpace.xs),
                                        AppStatusBadge(
                                          '$unreadCount 条未读',
                                          tone: AppStatusTone.accent,
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                              ),
                              SettingsSection(
                                padTop: false,
                                hasLeading: false,
                                children: [
                                  if (snapshot.messages.isEmpty)
                                    const SettingsRow(title: '暂无后勤消息'),
                                  for (final message in snapshot.messages)
                                    SettingsRow(
                                      title: message.title,
                                      truncateTitle: true,
                                      subtitleWidget: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            message.content,
                                            maxLines: 2,
                                            overflow: TextOverflow.ellipsis,
                                            style: AppTypography.body.copyWith(
                                              fontSize: 13,
                                              color: p.muted,
                                              height: 1.4,
                                            ),
                                          ),
                                          const SizedBox(height: 4),
                                          Text(
                                            message.time,
                                            style: AppTypography.caption
                                                .copyWith(
                                                  color: p.subtle,
                                                  fontFeatures: const [
                                                    FontFeature.tabularFigures(),
                                                  ],
                                                ),
                                          ),
                                        ],
                                      ),
                                      trailing: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          if (message.unread) ...[
                                            const AppStatusBadge(
                                              '未读',
                                              tone: AppStatusTone.accent,
                                            ),
                                            const SizedBox(width: AppSpace.xs),
                                          ],
                                          const Icon(AppIcons.right, size: 14),
                                        ],
                                      ),
                                      onTap: () => AppPageRoutes.push<void>(
                                        context,
                                        LogisticsMessagePage(message: message),
                                      ),
                                    ),
                                ],
                              ),
                            ],
                          );

                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              heroCard,
                              SizedBox(
                                height: desktop ? AppSpace.xl : AppSpace.lg,
                              ),
                              if (wide)
                                Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Expanded(flex: 3, child: repairsSection),
                                    const SizedBox(width: AppSpace.lg),
                                    Expanded(flex: 2, child: messagesSection),
                                  ],
                                )
                              else ...[
                                repairsSection,
                                const SizedBox(height: AppSpace.xl),
                                messagesSection,
                              ],
                            ],
                          );
                        },
                      ),
                    ],
                  );
                },
              ),
            );
    if (widget.embedded) return body;
    return SubpageScaffold(
      title: '智慧后勤',
      actions: [?refreshAction],
      body: body,
    );
  }
}

class _LogisticsMetricTile extends StatelessWidget {
  const _LogisticsMetricTile({
    required this.label,
    required this.value,
    this.compact = false,
    this.valueColor,
  });

  final String label, value;
  final bool compact;
  final Color? valueColor;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 10 : 14,
        vertical: compact ? 10 : 12,
      ),
      decoration: BoxDecoration(
        color: p.subWell,
        borderRadius: BorderRadius.circular(AppRadii.subWell),
        border: Border.all(color: p.subWellRim),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTypography.caption.copyWith(color: p.muted),
          ),
          const SizedBox(height: 4),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: valueColor ?? p.ink,
              fontSize: compact ? 18 : 22,
              height: 1.2,
              fontWeight: FontWeight.w600,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}

class _RepairStatusGlyph extends StatelessWidget {
  const _RepairStatusGlyph({required this.repair});
  final LogisticsRepair repair;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final ({IconData icon, Color bg, Color fg, Color rim}) style;
    if (repair.completed && repair.evaluated) {
      style = (
        icon: AppIcons.checkCircle,
        bg: p.successSurface,
        fg: p.success,
        rim: p.successRim,
      );
    } else if (repair.completed && !repair.evaluated) {
      style = (
        icon: AppIcons.clock,
        bg: p.accentSoft,
        fg: p.primary,
        rim: p.accentRim,
      );
    } else {
      style = (
        icon: AppIcons.serviceLogistics,
        bg: p.insetSurface,
        fg: p.warning,
        rim: p.border,
      );
    }
    return ExcludeSemantics(
      child: Container(
        width: 34,
        height: 34,
        decoration: BoxDecoration(
          color: style.bg,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: style.rim),
        ),
        child: Icon(style.icon, size: 17, color: style.fg),
      ),
    );
  }
}

class LogisticsRepairPage extends ConsumerStatefulWidget {
  const LogisticsRepairPage({super.key, required this.repair});
  final LogisticsRepair repair;
  @override
  ConsumerState<LogisticsRepairPage> createState() =>
      _LogisticsRepairPageState();
}

class _LogisticsRepairPageState extends ConsumerState<LogisticsRepairPage>
    with LogisticsIdentityPage<LogisticsRepairPage> {
  Map<String, dynamic>? detail;
  LogisticsRepair? latest;
  bool withdrawable = false;
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() => perform(() async {
    final data = await ref
        .read(logisticsProvider.notifier)
        .run(
          (c) async => (
            detail: await c.repairDetail(widget.repair.id),
            canWithdraw: await c.canWithdraw(widget.repair.id),
          ),
        );
    final parsed = LogisticsRepair({
      ...data.detail,
      'logs': data.detail['logVOS'] ?? [],
      'workerName':
          ((data.detail['finishedInfo'] as Map?)?['workerList'] as List? ?? [])
              .map((w) => w['workerName'])
              .join('、'),
      'repairDeptName':
          data.detail['acceptDeptName'] ?? data.detail['repairDeptName'],
    });
    if (current) {
      detail = data.detail;
      latest = parsed;
      withdrawable = data.canWithdraw;
    }
  });

  @override
  Widget build(BuildContext context) {
    watchIdentity();
    final p = AppPalette.of(context);
    final desktop = !AppDensity.isTouch(context);
    final repair = latest ?? widget.repair;
    final finished = detail?['finishedInfo'] as Map?;
    final images = [
      for (final item in detail?['resourcesVOS'] as List? ?? [])
        if (item is Map && item['fileUrl'] is String) item['fileUrl'] as String,
    ];
    final canEvaluate = repair.completed && !repair.evaluated;

    return SubpageScaffold(
      title: '报修详情',
      isBusy: () => busy,
      actions: [AppRefreshButton(busy: busy, onRefresh: load)],
      body: AppPageViewport(
        maxWidth: AppLayout.readingMaxWidth,
        builder: (context, insets) => ListView(
          padding: insets + EdgeInsets.all(AppSpace.pageXOf(context)),
          children: [
            if (error != null)
              Padding(
                padding: const EdgeInsets.only(bottom: AppSpace.md),
                child: Text(error!, style: TextStyle(color: p.danger)),
              ),
            AppGlassSurface(
              hero: true,
              blur: 0,
              opacity: 1,
              padding: EdgeInsets.all(desktop ? AppSpace.lg : AppSpace.md),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Text(
                          repair.projectTitle,
                          style: AppTypography.cardTitle.copyWith(color: p.ink),
                        ),
                      ),
                      const SizedBox(width: AppSpace.sm),
                      AppStatusBadge(repair.status, tone: _repairTone(repair)),
                    ],
                  ),
                  const SizedBox(height: AppSpace.sm),
                  SelectableText(
                    repair.content,
                    style: AppTypography.body.copyWith(
                      color: p.inkBody,
                      height: 1.55,
                    ),
                  ),
                  if (canEvaluate || withdrawable) ...[
                    const SizedBox(height: AppSpace.md),
                    Wrap(
                      spacing: AppSpace.sm,
                      runSpacing: AppSpace.sm,
                      children: [
                        if (canEvaluate)
                          AppButton(
                            label: '评价维修',
                            compact: desktop,
                            onPressed: busy
                                ? null
                                : () async {
                                    final changed =
                                        await AppPageRoutes.push<bool>(
                                          context,
                                          LogisticsEvaluationPage(
                                            repairId: repair.id,
                                          ),
                                        );
                                    if (current && changed == true) {
                                      await ref
                                          .read(logisticsProvider.notifier)
                                          .afterMutation();
                                      await load();
                                    }
                                  },
                          ),
                        if (withdrawable)
                          AppButton(
                            label: '撤销报修',
                            kind: AppButtonKind.secondary,
                            compact: desktop,
                            busy: busy,
                            onPressed: () async {
                              final ok = await showAppConfirmDialog(
                                context,
                                title: '撤销这条报修？',
                                message: '撤销后服务部门将不再按此单继续处理。',
                                confirmLabel: '撤销报修',
                                destructive: true,
                              );
                              if (!current || !ok) return;
                              await perform(() async {
                                await ref
                                    .read(logisticsProvider.notifier)
                                    .run((c) => c.withdraw(repair.id));
                                if (current) {
                                  await ref
                                      .read(logisticsProvider.notifier)
                                      .afterMutation();
                                }
                              });
                              if (current) await load();
                            },
                          ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: AppSpace.lg),
            SettingsSection(
              header: '报修信息',
              padTop: false,
              hasLeading: false,
              children: [
                SettingsRow(
                  title: '故障地点',
                  subtitle: repair.address.isEmpty
                      ? repair.areaLabel
                      : '${repair.areaLabel}\n${repair.address}',
                ),
                if (repair.department.isNotEmpty)
                  SettingsRow(title: '服务单位', subtitle: repair.department),
                if (repair.worker.isNotEmpty)
                  SettingsRow(title: '维修人员', subtitle: repair.worker),
                if (finished?['paymentTypeName'] is String)
                  SettingsRow(
                    title: '收费类型',
                    subtitle: finished!['paymentTypeName'] as String,
                  ),
                if (finished?['totalCost'] is num &&
                    (finished!['totalCost'] as num) > 0)
                  SettingsRow(
                    title: '维修费用',
                    subtitle: '${finished['totalCost']}元',
                  ),
                AppDisclosure(
                  title: '报修单号',
                  children: [SelectableText(repair.number)],
                ),
              ],
            ),
            if (images.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: AppSpace.md),
                child: LogisticsImages(paths: images),
              ),
            for (final kind in ['beforeImg', 'afterImg'])
              if (finished?[kind] is String &&
                  (finished![kind] as String).isNotEmpty)
                SettingsSection(
                  header: kind == 'beforeImg' ? '维修前' : '维修后',
                  hasLeading: false,
                  children: [
                    Padding(
                      padding: const EdgeInsets.all(AppSpace.md),
                      child: LogisticsImages(
                        paths: (finished[kind] as String).split(','),
                      ),
                    ),
                  ],
                ),
            const SizedBox(height: AppSpace.lg),
            const AppSectionHeading(child: Text('工单进度')),
            Panel(
              lifted: true,
              outlined: true,
              padding: const EdgeInsets.all(AppSpace.lg),
              child: repair.logs.isEmpty
                  ? Text(
                      '暂无进度记录',
                      style: AppTypography.body.copyWith(color: p.muted),
                    )
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (var i = 0; i < repair.logs.length; i++)
                          _TimelineStep(
                            log: repair.logs[i],
                            active: i == 0,
                            last: i == repair.logs.length - 1,
                          ),
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TimelineStep extends StatelessWidget {
  const _TimelineStep({
    required this.log,
    required this.active,
    required this.last,
  });

  final LogisticsRepairLog log;
  final bool active, last;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: 20,
            child: Column(
              children: [
                const SizedBox(height: 4),
                Container(
                  width: active ? 10 : 8,
                  height: active ? 10 : 8,
                  decoration: BoxDecoration(
                    color: active ? p.primary : p.borderStrong,
                    shape: BoxShape.circle,
                    boxShadow: active
                        ? [
                            BoxShadow(
                              color: p.primary.withValues(alpha: .28),
                              blurRadius: 6,
                              spreadRadius: 2,
                            ),
                          ]
                        : null,
                  ),
                ),
                if (!last)
                  Expanded(
                    child: Container(
                      width: 1.5,
                      margin: const EdgeInsets.symmetric(vertical: 4),
                      color: p.divider,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: AppSpace.sm),
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(bottom: last ? 0 : AppSpace.md),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: AppSpace.sm,
                    runSpacing: 2,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        log.title,
                        style: AppTypography.body.copyWith(
                          fontWeight: active
                              ? FontWeight.w600
                              : FontWeight.w500,
                          color: active ? p.ink : p.inkBody,
                        ),
                      ),
                      if (log.time.isNotEmpty)
                        Text(
                          log.time,
                          style: AppTypography.caption.copyWith(
                            color: p.subtle,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                    ],
                  ),
                  if (log.content.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      log.content,
                      style: AppTypography.body.copyWith(
                        fontSize: 13,
                        color: p.muted,
                        height: 1.45,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

AppStatusTone _repairTone(LogisticsRepair repair) {
  if (repair.completed && !repair.evaluated) return AppStatusTone.accent;
  if (repair.completed) return AppStatusTone.success;
  return AppStatusTone.warning;
}

String _shortTime(String raw) {
  final trimmed = raw.trim();
  if (trimmed.length >= 16) return trimmed.substring(5, 16);
  return trimmed;
}

String _date(DateTime value) =>
    '${value.year}-${value.month.toString().padLeft(2, '0')}-${value.day.toString().padLeft(2, '0')} ${value.hour.toString().padLeft(2, '0')}:${value.minute.toString().padLeft(2, '0')}';
