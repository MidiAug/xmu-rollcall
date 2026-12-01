import 'dart:io';

import 'package:file_selector/file_selector.dart' as file_selector;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:xmu_rollcall/app/app_settings_glyph.dart';
import 'package:xmu_rollcall/app/app_toast.dart';
import 'package:xmu_rollcall/app/chrome.dart';
import 'package:xmu_rollcall/core/theme/app_tokens.dart';
import 'package:xmu_rollcall/platform/platform_hooks.dart';

import 'agenda_ics_exporter.dart';
import 'agenda_models.dart';
import 'agenda_providers.dart';

class AgendaPage extends ConsumerStatefulWidget {
  const AgendaPage({
    super.key,
    this.onCopyIcs,
    this.onExportIcs,
    this.embedded = false,
  });

  final Future<void> Function(String icsContent)? onCopyIcs;
  final Future<void> Function(String icsContent, String filename)? onExportIcs;
  final bool embedded;

  @override
  ConsumerState<AgendaPage> createState() => _AgendaPageState();
}

class _AgendaPageState extends ConsumerState<AgendaPage> {
  AgendaFilter _filter = AgendaFilter.all;
  bool _exporting = false;

  Future<void> _copyIcs(List<AgendaItem> items) async {
    if (items.isEmpty) {
      AppToast.show(context, '当前筛选下暂无可导出的日程', error: true);
      return;
    }
    final now = ref.read(agendaNowProvider)();
    final ics = buildAgendaIcs(items, now: now);
    if (widget.onCopyIcs != null) {
      await widget.onCopyIcs!(ics);
    } else {
      await Clipboard.setData(ClipboardData(text: ics));
    }
    if (!mounted) return;
    AppToast.show(context, '已复制 ICS 日历文本（${items.length} 项）');
  }

  Future<void> _exportIcs(List<AgendaItem> items) async {
    if (_exporting) return;
    if (items.isEmpty) {
      AppToast.show(context, '当前筛选下暂无可导出的日程', error: true);
      return;
    }
    setState(() => _exporting = true);
    try {
      final now = ref.read(agendaNowProvider)();
      final ics = buildAgendaIcs(items, now: now);
      final stamp =
          '${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}';
      final filename = 'xmu-agenda-$stamp.ics';

      if (widget.onExportIcs != null) {
        await widget.onExportIcs!(ics, filename);
        if (!mounted) return;
        AppToast.show(context, '已导出 $filename');
        return;
      }

      if (PlatformHooks.isDesktop) {
        final location = await file_selector.getSaveLocation(
          suggestedName: filename,
          acceptedTypeGroups: const [
            file_selector.XTypeGroup(
              label: '系统日历文件 (ICS)',
              extensions: ['ics'],
            ),
          ],
        );
        if (location != null) {
          await File(location.path).writeAsString(ics);
        }
        if (!mounted) return;
        AppToast.show(
          context,
          location == null ? '已取消保存' : '已保存日程文件 $filename',
        );
        return;
      }

      final dir = await getTemporaryDirectory();
      final file = File('${dir.path}/$filename');
      await file.writeAsString(ics);
      final result = await SharePlus.instance.share(
        ShareParams(
          files: [XFile(file.path, mimeType: 'text/calendar')],
          title: '厦大日程',
        ),
      );
      if (!mounted) return;
      AppToast.show(
        context,
        result.status == ShareResultStatus.dismissed
            ? '已取消分享'
            : '已生成日历文件并交给系统分享',
      );
    } catch (_) {
      if (mounted) {
        AppToast.show(context, '导出日程失败，请重试', error: true);
      }
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final asyncItems = ref.watch(agendaItemsProvider);
    final allItems = asyncItems.valueOrNull ?? const <AgendaItem>[];
    final filtered = allItems
        .where((item) => _filter.matches(item.kind))
        .toList(growable: false);
    final now = ref.watch(agendaNowProvider)();

    final padX = AppSpace.pageXOf(context);
    final topPad = widget.embedded ? AppSpace.md : padX;
    final pagePadding = EdgeInsets.fromLTRB(padX, topPad, padX, padX);

    final body = AppPageViewport(
      maxWidth: AppLayout.workspaceMaxWidth,
      builder: (context, contentInsets) => LayoutBuilder(
        builder: (context, constraints) {
          final wide = constraints.maxWidth >= 840;
          return asyncItems.when(
            skipLoadingOnReload: asyncItems.hasValue,
            skipLoadingOnRefresh: asyncItems.hasValue,
            loading: () => const Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CircularProgressIndicator(),
                  SizedBox(height: 16),
                  Text('正在聚合本地日程…'),
                ],
              ),
            ),
            error: (_, _) => Center(
              child: Padding(
                padding: contentInsets + pagePadding,
                child: const Panel(
                  outlined: true,
                  child: EmptyHint(
                    icon: AppIcons.calendar,
                    title: '无法读取本地日程缓存',
                    detail: '请先在课表、作业或考试页面完成本地数据同步',
                  ),
                ),
              ),
            ),
            data: (items) {
              if (wide) {
                return SingleChildScrollView(
                  padding: contentInsets + pagePadding,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Align(
                        alignment: Alignment.centerLeft,
                        child: _buildFilterBar(compact: true),
                      ),
                      const SizedBox(height: AppSpace.lg),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: _buildTimeline(context, filtered, now),
                          ),
                          const SizedBox(width: AppSpace.xl),
                          SizedBox(
                            width: 320,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                const AppSectionHeading(
                                  child: Text('近期倒计时'),
                                ),
                                _AgendaCountdownCard(items: items, now: now),
                                const SizedBox(height: AppSpace.lg),
                                _buildExportPanel(context, filtered),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                );
              }

              return ListView(
                padding: contentInsets + pagePadding,
                children: [
                  const AppSectionHeading(child: Text('近期倒计时')),
                  _AgendaCountdownCard(items: items, now: now),
                  const SizedBox(height: AppSpace.md),
                  _buildFilterBar(compact: false),
                  const SizedBox(height: AppSpace.md),
                  _buildTimeline(context, filtered, now),
                  const SizedBox(height: AppSpace.lg),
                  _buildExportPanel(context, filtered),
                ],
              );
            },
          );
        },
      ),
    );

    if (widget.embedded) return body;

    return SubpageScaffold(
      title: '日程中枢',
      actions: [
        AppIconButton(
          tooltip: '复制 ICS 日历文本',
          onPressed: filtered.isEmpty ? null : () => _copyIcs(filtered),
          icon: const Icon(AppIcons.copy),
        ),
      ],
      body: body,
    );
  }

  Widget _buildFilterBar({required bool compact}) {
    return AppSegmentedControl<AgendaFilter>(
      value: _filter,
      expanded: !compact,
      compact: compact,
      trackOnTouch: !compact,
      onChanged: (next) => setState(() => _filter = next),
      segments: const [
        AppSegment(value: AgendaFilter.all, label: '全部'),
        AppSegment(value: AgendaFilter.classes, label: '课程'),
        AppSegment(value: AgendaFilter.homework, label: '作业'),
        AppSegment(value: AgendaFilter.exams, label: '考试'),
      ],
    );
  }

  Widget _buildTimeline(
    BuildContext context,
    List<AgendaItem> items,
    DateTime now,
  ) {
    if (items.isEmpty) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const AppSectionHeading(child: Text('日程安排')),
          Panel(
            outlined: true,
            lifted: true,
            padding: const EdgeInsets.symmetric(vertical: AppSpace.xxl),
            child: EmptyHint(
              icon: AppIcons.calendar,
              title: _filter == AgendaFilter.all
                  ? '近期暂无已缓存日程'
                  : '暂无${_filter.label}日程',
              detail: '日程中枢仅聚合本机已有课表、作业与考试缓存，不会产生额外网络请求',
            ),
          ),
        ],
      );
    }

    final groups = <DateTime, List<AgendaItem>>{};
    for (final item in items) {
      final day = DateTime(
        item.startAt.year,
        item.startAt.month,
        item.startAt.day,
      );
      groups.putIfAbsent(day, () => []).add(item);
    }
    final days = groups.keys.toList()..sort();
    final showCategoryBadge = _filter == AgendaFilter.all;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < days.length; i++) ...[
          if (i > 0) const SizedBox(height: AppSpace.lg),
          AppSectionHeading(child: Text(_formatDayHeading(days[i], now))),
          Panel(
            outlined: true,
            lifted: true,
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var j = 0; j < groups[days[i]]!.length; j++) ...[
                  if (j > 0)
                    Divider(
                      height: 1,
                      thickness: 1,
                      color: AppPalette.of(context).divider,
                      indent: 78,
                      endIndent: 16,
                    ),
                  _AgendaTimelineRow(
                    item: groups[days[i]]![j],
                    now: now,
                    showCategoryBadge: showCategoryBadge,
                  ),
                ],
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildExportPanel(BuildContext context, List<AgendaItem> items) {
    final p = AppPalette.of(context);
    final isDesktop = PlatformHooks.isDesktop;

    return SettingsSection(
      header: '系统日历导出',
      padTop: false,
      children: [
        SettingsRow(
          leading: const AppSettingsGlyph(AppSettingsGlyphKind.calendar),
          title: '标准 ICS 格式',
          subtitle: '支持 Apple 日历、Google 日历与 Outlook 订阅导入',
          trailing: Text(
            '${items.length} 项',
            style: Theme.of(context).textTheme.labelLarge?.copyWith(
              color: p.muted,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AppButton(
                label: isDesktop ? '保存为 .ics 文件' : '分享 .ics 到日历',
                icon: isDesktop ? AppIcons.download : AppIcons.share,
                busy: _exporting,
                onPressed: items.isEmpty ? null : () => _exportIcs(items),
              ),
              const SizedBox(height: AppSpace.sm),
              AppButton(
                label: '复制 ICS 文本',
                icon: AppIcons.copy,
                kind: AppButtonKind.secondary,
                onPressed: items.isEmpty ? null : () => _copyIcs(items),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _AgendaCountdownCard extends StatelessWidget {
  const _AgendaCountdownCard({required this.items, required this.now});

  final List<AgendaItem> items;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final upcoming = items
        .where((item) => !item.startAt.isBefore(now))
        .toList(growable: false);
    final next = upcoming.isNotEmpty ? upcoming.first : null;

    final classCount = items
        .where((e) => e.kind == AgendaItemKind.classSession)
        .length;
    final homeworkCount = items
        .where((e) => e.kind == AgendaItemKind.homeworkDue)
        .length;
    final examCount = items.where((e) => e.kind == AgendaItemKind.exam).length;

    return AppGlassSurface(
      hero: true,
      blur: 0,
      opacity: 1,
      cacheShadows: !kIsWeb && defaultTargetPlatform == TargetPlatform.windows,
      padding: const EdgeInsets.all(AppSpace.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (next != null) ...[
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(
                  child: AppTruncatedText(
                    next.title,
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: p.ink,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                AppStatusBadge(
                  formatRelativeCountdown(next.startAt.difference(now)),
                  pill: true,
                  tone: next.urgent
                      ? AppStatusTone.danger
                      : AppStatusTone.accent,
                ),
              ],
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 12,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  _formatShortTimeRange(next),
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: p.muted,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                if (next.location.isNotEmpty)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(AppIcons.location, size: 13, color: p.muted),
                      const SizedBox(width: 3),
                      Flexible(
                        child: AppTruncatedText(
                          next.location,
                          style: Theme.of(
                            context,
                          ).textTheme.bodySmall?.copyWith(color: p.muted),
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          ] else ...[
            Text(
              '近期暂无待办日程',
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w600,
                color: p.ink,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              '已缓存的课程、作业与考试将在此汇总',
              style: Theme.of(
                context,
              ).textTheme.bodySmall?.copyWith(color: p.muted),
            ),
          ],
          const SizedBox(height: AppSpace.md),
          Row(
            children: [
              Expanded(
                child: _AgendaStatCell(label: '课程', count: classCount),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _AgendaStatCell(label: '作业', count: homeworkCount),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _AgendaStatCell(label: '考试', count: examCount),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _AgendaStatCell extends StatelessWidget {
  const _AgendaStatCell({required this.label, required this.count});

  final String label;
  final int count;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: p.subWell,
        borderRadius: BorderRadius.circular(AppRadii.subWell),
        border: Border.all(color: p.subWellRim),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: Theme.of(
              context,
            ).textTheme.labelSmall?.copyWith(color: p.muted),
          ),
          const SizedBox(height: 2),
          Text(
            '$count',
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w700,
              color: p.ink,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}

class _AgendaTimelineRow extends StatelessWidget {
  const _AgendaTimelineRow({
    required this.item,
    required this.now,
    this.showCategoryBadge = true,
  });

  final AgendaItem item;
  final DateTime now;
  final bool showCategoryBadge;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final ongoing =
        item.kind != AgendaItemKind.homeworkDue &&
        !now.isBefore(item.startAt) &&
        now.isBefore(item.effectiveEndAt);
    final ended = now.isAfter(item.effectiveEndAt);
    final accent = switch (item.kind) {
      AgendaItemKind.classSession => p.primary,
      AgendaItemKind.homeworkDue => item.urgent ? p.danger : p.documentAccent,
      AgendaItemKind.exam => p.danger,
      AgendaItemKind.lecture => p.success,
      AgendaItemKind.alert => p.danger,
    };

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 52,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _formatClock(item.startAt),
                  style: Theme.of(context).textTheme.labelLarge?.copyWith(
                    fontWeight: FontWeight.w600,
                    color: ended ? p.muted : p.ink,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                if (item.endAt != null &&
                    item.kind != AgendaItemKind.homeworkDue) ...[
                  const SizedBox(height: 2),
                  Text(
                    _formatClock(item.endAt!),
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      color: p.muted,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ],
            ),
          ),
          Container(
            width: 3,
            height: 36,
            margin: const EdgeInsets.only(right: 9, top: 2),
            decoration: BoxDecoration(
              color: ended ? accent.withValues(alpha: 0.35) : accent,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: AppTruncatedText(
                        item.title,
                        style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                          fontWeight: FontWeight.w600,
                          color: ended ? p.muted : p.ink,
                        ),
                      ),
                    ),
                    if (ongoing) ...[
                      const SizedBox(width: 8),
                      const AppStatusBadge(
                        '进行中',
                        tone: AppStatusTone.accent,
                      ),
                    ] else if (item.urgent) ...[
                      const SizedBox(width: 8),
                      const AppStatusBadge(
                        '临近',
                        tone: AppStatusTone.danger,
                      ),
                    ] else if (showCategoryBadge) ...[
                      const SizedBox(width: 8),
                      AppStatusBadge(
                        item.kind.label,
                        tone: AppStatusTone.neutral,
                      ),
                    ],
                  ],
                ),
                if (item.subtitle.isNotEmpty || item.location.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Wrap(
                    spacing: 12,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      if (item.subtitle.isNotEmpty)
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 360),
                          child: AppTruncatedText(
                            item.subtitle,
                            style: Theme.of(
                              context,
                            ).textTheme.bodySmall?.copyWith(color: p.muted),
                          ),
                        ),
                      if (item.location.isNotEmpty)
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(AppIcons.location, size: 13, color: p.muted),
                            const SizedBox(width: 3),
                            Flexible(
                              child: AppTruncatedText(
                                item.location,
                                style: Theme.of(context).textTheme.bodySmall
                                    ?.copyWith(color: p.muted),
                              ),
                            ),
                          ],
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

String _formatClock(DateTime dt) =>
    '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';

String _formatShortTimeRange(AgendaItem item) {
  final date = '${item.startAt.month}月${item.startAt.day}日';
  final start = _formatClock(item.startAt);
  if (item.kind == AgendaItemKind.homeworkDue) {
    return '$date $start 截止';
  }
  final end = item.endAt != null ? _formatClock(item.endAt!) : '';
  return end.isNotEmpty ? '$date $start - $end' : '$date $start';
}

String _formatDayHeading(DateTime day, DateTime now) {
  final today = DateTime(now.year, now.month, now.day);
  final diff = day.difference(today).inDays;
  const weekdays = ['周一', '周二', '周三', '周四', '周五', '周六', '周日'];
  final weekday = weekdays[day.weekday - 1];
  final dateLabel = '${day.month}月${day.day}日 $weekday';
  if (diff == 0) return '今天  $dateLabel';
  if (diff == 1) return '明天  $dateLabel';
  if (diff == -1) return '昨天  $dateLabel';
  return dateLabel;
}
