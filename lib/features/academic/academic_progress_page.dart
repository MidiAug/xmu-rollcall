import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:xmu_rollcall/app/chrome.dart';
import 'package:xmu_rollcall/core/theme/app_tokens.dart';
import 'package:xmu_rollcall/features/auth/auth_controller.dart';
import 'package:xmu_rollcall/features/browser/campus_website.dart';
import 'academic_progress_provider.dart';

/// 工具页「培养完成情况」条目右侧的学分摘要（仅读磁盘缓存，不触发网络）。
class AcademicProgressCreditsTrailing extends ConsumerWidget {
  const AcademicProgressCreditsTrailing({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final primary = ref
        .watch(academicProgressCachedSummaryProvider)
        .valueOrNull
        ?.primaryCredit;
    if (primary == null) return const SizedBox.shrink();
    final p = AppPalette.of(context);
    final touch = AppMobileUi.useTouchChrome(context);
    final base = AppTypography.caption.copyWith(
      fontSize: touch ? 12 : 12.5,
      height: 1.25,
      color: p.muted,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    final completed = formatAcademicCredit(primary.completedCredits);
    final required = formatAcademicCredit(primary.requiredCredits);
    final done = primary.remainingCredits <= 0;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Text(
              completed,
              style: base.copyWith(
                fontSize: touch ? 14 : 15.5,
                color: done ? p.success : p.ink,
                fontWeight: FontWeight.w600,
                height: 1.1,
              ),
            ),
            Text('/$required', style: base.copyWith(height: 1.1)),
          ],
        ),
        if (!touch) ...[
          const SizedBox(height: 2),
          Text(
            done ? '已达标' : '学分',
            style: base.copyWith(
              fontSize: 10.5,
              height: 1.15,
              color: done ? p.success : p.subtle,
            ),
          ),
        ],
      ],
    );
  }
}

class AcademicProgressPage extends ConsumerStatefulWidget {
  const AcademicProgressPage({super.key, this.embedded = false});
  final bool embedded;
  @override
  ConsumerState<AcademicProgressPage> createState() =>
      _AcademicProgressPageState();
}

class _AcademicProgressPageState extends ConsumerState<AcademicProgressPage> {
  bool _pendingOnly = true;
  Future<void> _refresh() async {
    try {
      await ref.read(academicProgressProvider.notifier).refresh();
    } catch (_) {
      /* Provider retains the old result and error. */
    }
  }

  @override
  Widget build(BuildContext context) {
    final signedIn = ref.watch(authControllerProvider).isSignedIn;
    final data = signedIn ? ref.watch(academicProgressProvider) : null;
    final notifier = signedIn
        ? ref.read(academicProgressProvider.notifier)
        : null;
    final p = AppPalette.of(context);
    final refreshAction = signedIn
        ? AppRefreshButton(
            tooltip: '核对教务结果',
            busy: notifier!.updating,
            onRefresh: _refresh,
          )
        : null;
    final body = !signedIn
        ? const EmptyHint(
            icon: AppIcons.person,
            title: '请先登录',
            detail: '查看所选账号的培养进度',
          )
        : data!.when(
            skipLoadingOnReload: false,
            skipLoadingOnRefresh: data.hasValue,
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (error, _) => EmptyHint(
              icon: AppIcons.document,
              title: '暂时无法读取培养进度',
              detail: error is FormatException
                  ? error.message
                  : '请稍后重试，或重新登录所选账号',
              action: AppButton(label: '重试', onPressed: _refresh),
            ),
              data: (snapshot) {
                final modules = buildAcademicProgressModuleOverview(
                  snapshot.modules,
                );
                final summary = snapshot.graduate && snapshot.credits.isNotEmpty
                    ? [snapshot.credits.last]
                    : snapshot.credits;
                final outline = snapshot.graduate && snapshot.credits.length > 1
                    ? snapshot.credits
                          .take(snapshot.credits.length - 1)
                          .toList(growable: false)
                    : const <AcademicCreditProgress>[];
                final courseGroups = <String, List<AcademicProgressCourse>>{};
                for (final course in snapshot.courses) {
                  final key = course.category.isEmpty ? '培养环节' : course.category;
                  courseGroups.putIfAbsent(key, () => []).add(course);
                }
                Future<void> official() => openCampusWebsite(
                  context,
                  title: '培养完成情况',
                  url: Uri.https('jw.xmu.edu.cn', '/appShow', {
                    'appId': snapshot.applicationId,
                  }),
                );
                return AppPageViewport(
                  maxWidth: AppLayout.workspaceMaxWidth,
                  builder: (context, insets) {
                    final padX = AppSpace.pageXOf(context);
                    return ListView(
                      padding:
                          insets +
                          EdgeInsets.fromLTRB(
                            padX,
                            widget.embedded ? AppSpace.md : padX,
                            padX,
                            padX,
                          ),
                      children: [
                      if (notifier!.updating)
                        Padding(
                          padding: const EdgeInsets.only(bottom: AppSpace.md),
                          child: Panel(
                            inset: true,
                            padding: const EdgeInsets.symmetric(
                              horizontal: AppSpace.md,
                              vertical: AppSpace.sm,
                            ),
                            child: Text(
                              '正在核对教务…',
                              style: AppTypography.caption.copyWith(
                                color: p.muted,
                              ),
                            ),
                          ),
                        ),
                      if (notifier.warning case final warning?)
                        Padding(
                          padding: const EdgeInsets.only(bottom: AppSpace.md),
                          child: Panel(
                            inset: true,
                            padding: const EdgeInsets.symmetric(
                              horizontal: AppSpace.md,
                              vertical: AppSpace.sm,
                            ),
                            child: Text(
                              warning,
                              style: AppTypography.caption.copyWith(
                                color: p.warning,
                              ),
                            ),
                          ),
                        ),
                      for (final item in summary)
                        Padding(
                          padding: const EdgeInsets.only(bottom: AppSpace.lg),
                          child: _ProgressOverview(item: item),
                        ),
                      if (outline.isNotEmpty) ...[
                        SettingsSection(
                          padTop: false,
                          hasLeading: false,
                          children: [
                            for (final row in outline)
                              SettingsRow(
                                title: row.title,
                                subtitle:
                                    '已完成 ${formatAcademicCredit(row.completedCredits)} / ${formatAcademicCredit(row.requiredCredits)} 学分',
                                trailing: AppStatusBadge(
                                  row.remainingCredits <= 0
                                      ? '已满足'
                                      : '尚缺 ${formatAcademicCredit(row.remainingCredits)}',
                                  tone: row.remainingCredits <= 0
                                      ? AppStatusTone.neutral
                                      : AppStatusTone.warning,
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: AppSpace.lg),
                      ],
                      if (snapshot.credits.isEmpty)
                        const Padding(
                          padding: EdgeInsets.only(bottom: AppSpace.lg),
                          child: Panel(
                            padding: EdgeInsets.all(AppSpace.lg),
                            child: Text('教务暂未提供培养进度。'),
                          ),
                        ),
                      if (modules.isNotEmpty) ...[
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            Expanded(
                              child: Wrap(
                                spacing: AppSpace.sm,
                                runSpacing: 2,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  Text(
                                    '课程分类',
                                    style: AppTypography.sectionTitle.copyWith(
                                      color: p.ink,
                                    ),
                                  ),
                                  Text(
                                    _pendingOnly
                                        ? (modules.pendingItems.isNotEmpty
                                              ? '待补 ${modules.pendingItems.length} 项'
                                              : '全部已满足')
                                        : (modules.pendingGroupCount > 0
                                              ? '共 ${modules.groups.length} 类，待满足 ${modules.pendingGroupCount} 类'
                                              : '共 ${modules.groups.length} 类'),
                                    style: AppTypography.caption.copyWith(
                                      color: p.muted,
                                      fontFeatures: const [
                                        FontFeature.tabularFigures(),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: AppSpace.sm),
                            AppSegmentedControl<bool>(
                              value: _pendingOnly,
                              compact: true,
                              segments: const [
                                AppSegment(value: true, label: '待满足'),
                                AppSegment(value: false, label: '全部'),
                              ],
                              onChanged: (value) =>
                                  setState(() => _pendingOnly = value),
                            ),
                          ],
                        ),
                        const SizedBox(height: AppSpace.sm),
                        if (_pendingOnly) ...[
                          if (modules.pendingItems.isNotEmpty)
                            SettingsSection(
                              padTop: false,
                              hasLeading: false,
                              children: [
                                for (final item in modules.pendingItems)
                                  _ModuleFlatRow(
                                    key: ValueKey(
                                      'progress-gap-${item.module.planIndex}-${item.module.id}',
                                    ),
                                    item: item,
                                  ),
                              ],
                            )
                          else
                            Panel(
                              padding: const EdgeInsets.all(AppSpace.xl),
                              child: Center(
                                child: Text(
                                  '教务已记录的分类均满足要求。',
                                  style: AppTypography.body.copyWith(
                                    color: p.muted,
                                  ),
                                ),
                              ),
                            ),
                        ] else
                          SettingsSection(
                            padTop: false,
                            hasLeading: false,
                            children: [
                              for (final group in modules.groups)
                                _ModuleGroupSection(group: group),
                            ],
                          ),
                        const SizedBox(height: AppSpace.lg),
                      ],
                      if (courseGroups.isNotEmpty) ...[
                        Padding(
                          padding: const EdgeInsets.only(bottom: AppSpace.sm),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  '必选课程与培养环节',
                                  style: AppTypography.sectionTitle.copyWith(
                                    color: p.ink,
                                  ),
                                ),
                              ),
                              Text(
                                '共 ${snapshot.courses.length} 项',
                                style: AppTypography.caption.copyWith(
                                  color: p.muted,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                        SettingsSection(
                          padTop: false,
                          hasLeading: false,
                          children: [
                            for (final entry in courseGroups.entries)
                              AppDisclosure(
                                title: entry.key,
                                subtitle: _courseGroupSubtitle(entry.value),
                                children: [
                                  for (final course in entry.value)
                                    SettingsRow(
                                      title: course.title,
                                      truncateTitle: true,
                                      subtitle: _courseSubtitle(course),
                                      subtitleMaxLines: 3,
                                      trailing: _CourseTrailing(course: course),
                                    ),
                                ],
                              ),
                          ],
                        ),
                        const SizedBox(height: AppSpace.lg),
                      ],
                      if (!snapshot.detailsAvailable)
                        Padding(
                          padding: const EdgeInsets.only(bottom: AppSpace.md),
                          child: Panel(
                            inset: true,
                            padding: const EdgeInsets.symmetric(
                              horizontal: AppSpace.md,
                              vertical: AppSpace.sm,
                            ),
                            child: Text(
                              notifier.updating
                                  ? '正在补齐课程分类，先显示上次学分汇总。'
                                  : '上次仅保存了学分汇总，可重试读取课程分类。',
                              style: AppTypography.caption.copyWith(
                                color: p.muted,
                              ),
                            ),
                          ),
                        ),
                      Panel(
                        padding: EdgeInsets.zero,
                        child: AppDisclosure(
                          title: '数据来源与计算说明',
                          headerKey: const ValueKey(
                            'progress-source-disclosure',
                          ),
                          children: [
                            Text(
                              '上次核对 ${_stamp(snapshot.fetchedAt)}',
                              style: AppTypography.caption.copyWith(
                                color: p.muted,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                            for (final row in snapshot.credits.where(
                              (e) => e.calculatedAt.isNotEmpty,
                            ))
                              Padding(
                                padding: const EdgeInsets.only(
                                  top: AppSpace.xs,
                                ),
                                child: Text(
                                  '教务计算时间 ${row.calculatedAt}',
                                  style: AppTypography.caption.copyWith(
                                    color: p.muted,
                                    fontFeatures: const [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                              ),
                            const SizedBox(height: AppSpace.sm),
                            Text(
                              snapshot.graduate
                                  ? '来源为研究生学业与科研信息。课程学分包含在总学分内，必选明细不代表完整成绩单。'
                                  : '来源为本科生学业完成查询。分类存在包含关系，不直接相加；是否满足按教务计算结果显示。',
                              style: AppTypography.caption.copyWith(
                                color: p.muted,
                                height: 1.55,
                              ),
                            ),
                            if (!snapshot.graduate) ...[
                              const SizedBox(height: AppSpace.xs),
                              Text(
                                '刷新只读取已有结果。教务“重新计算”会发起服务器计算，新成绩未计入时可前往操作。',
                                style: AppTypography.caption.copyWith(
                                  color: p.muted,
                                  height: 1.55,
                                ),
                              ),
                            ],
                            const SizedBox(height: AppSpace.md),
                            Wrap(
                              spacing: AppSpace.sm,
                              runSpacing: AppSpace.sm,
                              children: [
                                AppButton(
                                  label: '查看教务明细',
                                  kind: AppButtonKind.secondary,
                                  icon: AppIcons.externalLink,
                                  compact: true,
                                  onPressed: official,
                                ),
                                if (!snapshot.graduate)
                                  AppButton(
                                    label: '到教务重新计算',
                                    kind: AppButtonKind.quiet,
                                    compact: true,
                                    onPressed: official,
                                  ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  );
                  },
                );
              },
            );
    if (widget.embedded) {
      return body;
    }
    return SubpageScaffold(
      title: '培养完成情况',
      actions: [?refreshAction],
      body: body,
    );
  }
}

class _ProgressOverview extends StatelessWidget {
  const _ProgressOverview({required this.item});
  final AcademicCreditProgress item;
  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final touch = AppMobileUi.useTouchChrome(context);
    final ratio = item.requiredCredits > 0
        ? (item.completedCredits / item.requiredCredits).clamp(0.0, 1.0)
        : 0.0;
    final done = item.requiredCredits > 0 && item.remainingCredits <= 0;
    final badge = done
        ? Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: p.successSurface,
              borderRadius: BorderRadius.circular(AppRadii.control),
              border: Border.all(color: p.successRim),
            ),
            child: Text(
              '已达标',
              style: AppTypography.caption.copyWith(
                color: p.success,
                fontWeight: FontWeight.w600,
              ),
            ),
          )
        : null;

    final primaryMetric = Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        if (item.requiredCredits > 0) ...[
          AppRingChart(
            progress: ratio,
            size: touch ? 64 : 72,
            strokeWidth: 6.5,
            color: done ? p.success : p.dataAccent,
            semanticsLabel: item.title,
            center: Text(
              '${(ratio * 100).round()}%',
              style: AppTypography.caption.copyWith(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: done ? p.success : p.ink,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
          const SizedBox(width: AppSpace.md),
        ],
        AppMetric(
          label: '已完成学分',
          value: formatAcademicCredit(item.completedCredits),
          valueSize: touch ? 38 : 44,
          valueColor: p.dataAccent,
        ),
      ],
    );

    final secondaryWells = Row(
      children: [
        Expanded(
          child: AppMetric(
            label: '要求学分',
            value: formatAcademicCredit(item.requiredCredits),
            valueSize: touch ? 24 : 26,
            inset: true,
          ),
        ),
        const SizedBox(width: AppSpace.md),
        Expanded(
          child: AppMetric(
            label: '尚缺学分',
            value: formatAcademicCredit(item.remainingCredits),
            valueSize: touch ? 24 : 26,
            valueColor: done ? p.success : p.ink,
            inset: true,
          ),
        ),
      ],
    );

    return AppGlassSurface(
      hero: true,
      blur: 0,
      opacity: 1,
      padding: EdgeInsets.all(touch ? 20 : 24),
      child: LayoutBuilder(
        builder: (context, bounds) {
          final wide = bounds.maxWidth >= 520;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(
                    child: Text(
                      item.title,
                      style: AppTypography.sectionTitle.copyWith(color: p.ink),
                    ),
                  ),
                  if (badge != null) ...[
                    const SizedBox(width: AppSpace.sm),
                    badge,
                  ],
                ],
              ),
              const SizedBox(height: AppSpace.lg),
              if (wide)
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    primaryMetric,
                    const SizedBox(width: AppSpace.xxl),
                    Expanded(child: secondaryWells),
                  ],
                )
              else ...[
                primaryMetric,
                const SizedBox(height: AppSpace.md),
                secondaryWells,
              ],
              if (item.selectedCredits case final selected?) ...[
                const SizedBox(height: AppSpace.md),
                Text(
                  '已选 ${formatAcademicCredit(selected)} 学分，单独列示',
                  style: AppTypography.caption.copyWith(
                    color: p.muted,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ],
          );
        },
      ),
    );
  }
}

class _CourseTrailing extends StatelessWidget {
  const _CourseTrailing({required this.course});
  final AcademicProgressCourse course;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final creditText = Text(
      '${formatAcademicCredit(course.credits)} 学分',
      style: AppTypography.control.copyWith(
        color: p.ink,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    );
    final status = _studyStatusLabel(course.studyState);
    if (status == null) return creditText;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        AppStatusBadge(
          status.label,
          tone: status.done ? AppStatusTone.neutral : AppStatusTone.warning,
        ),
        const SizedBox(width: AppSpace.sm),
        creditText,
      ],
    );
  }
}

({String label, bool done})? _studyStatusLabel(String state) {
  final trimmed = state.trim();
  if (trimmed.isEmpty) return null;
  if (trimmed == '是' || trimmed == '已修') {
    return (label: '已修', done: true);
  }
  if (trimmed == '否' || trimmed == '未修') {
    return (label: '未修', done: false);
  }
  return null;
}

String _courseGroupSubtitle(List<AcademicProgressCourse> courses) {
  final total = courses.fold<double>(0, (sum, item) => sum + item.credits);
  return '${courses.length} 项  共 ${formatAcademicCredit(total)} 学分';
}

String _courseSubtitle(AcademicProgressCourse course) {
  final hasMappedStatus = _studyStatusLabel(course.studyState) != null;
  return [
    if (!hasMappedStatus && course.studyState.isNotEmpty)
      '已修状态 ${course.studyState}',
    if (course.grade.isNotEmpty) '成绩 ${course.grade}',
    if (course.semester.isNotEmpty) course.semester,
    if (course.choiceRequirement.isNotEmpty) course.choiceRequirement,
  ].join('  ');
}

String _moduleStatsCaption(AcademicProgressModule row) =>
    '${formatAcademicCredit(row.completedCredits)} / ${formatAcademicCredit(row.requiredCredits)} 学分${row.requiredCourses != null && row.requiredCourses! > 0 ? '  ${row.completedCourses?.toString() ?? '未提供'} / ${row.requiredCourses} 门' : ''}';

Widget? _moduleGapBadge(AcademicProgressModule row) {
  final satisfied = row.satisfied;
  if (satisfied == null) return null;
  if (satisfied) {
    return const AppStatusBadge('已满足', tone: AppStatusTone.neutral);
  }
  if (row.remainingCredits > 0) {
    return AppStatusBadge(
      '差 ${formatAcademicCredit(row.remainingCredits)} 学分',
      tone: AppStatusTone.warning,
    );
  }
  final courseGap = academicProgressRemainingCourses(row);
  if (courseGap > 0) {
    return AppStatusBadge('差 $courseGap 门', tone: AppStatusTone.warning);
  }
  return const AppStatusBadge('待满足', tone: AppStatusTone.warning);
}

class _ModuleFlatRow extends StatelessWidget {
  const _ModuleFlatRow({super.key, required this.item});
  final AcademicProgressModuleItem item;

  @override
  Widget build(BuildContext context) {
    final stats = _moduleStatsCaption(item.module);
    final path = item.pathLabel;
    final subtitle = path.isEmpty ? stats : '$path\n$stats';
    return SettingsRow(
      title: item.module.title,
      subtitle: subtitle,
      subtitleMaxLines: 3,
      trailing: _moduleGapBadge(item.module),
    );
  }
}

class _ModuleGroupSection extends StatelessWidget {
  const _ModuleGroupSection({required this.group});
  final AcademicProgressModuleGroup group;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final root = group.root;
    return AppDisclosure(
      key: ValueKey('progress-module-${root.planIndex}-${root.id}'),
      title: root.title,
      subtitle: _moduleStatsCaption(root),
      trailing: _moduleGapBadge(root),
      initiallyExpanded: group.hasPending,
      contentPadding: const EdgeInsets.only(bottom: AppSpace.xs),
      children: [
        for (final item in group.items)
          Padding(
            padding: const EdgeInsets.only(left: AppSpace.md),
            child: DecoratedBox(
              decoration: BoxDecoration(
                border: Border(left: BorderSide(color: p.divider)),
              ),
              child: AppDisclosure(
                key: ValueKey(
                  'progress-item-${item.module.planIndex}-${item.module.id}',
                ),
                title: item.module.title,
                subtitle: item.pathLabel.isEmpty
                    ? _moduleStatsCaption(item.module)
                    : '${item.pathLabel}\n${_moduleStatsCaption(item.module)}',
                trailing: _moduleGapBadge(item.module),
                headerPadding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 10,
                ),
                children: const [],
              ),
            ),
          ),
      ],
    );
  }
}

String _stamp(DateTime value) =>
    '${value.year}-${value.month.toString().padLeft(2, '0')}-${value.day.toString().padLeft(2, '0')} ${value.hour.toString().padLeft(2, '0')}:${value.minute.toString().padLeft(2, '0')}';
