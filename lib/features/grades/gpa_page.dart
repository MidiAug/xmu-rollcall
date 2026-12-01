import 'package:xmu_rollcall/app/app_dialogs.dart';
import 'package:xmu_rollcall/app/app_page_routes.dart';
import 'package:xmu_rollcall/app/app_checkbox.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:xmu_rollcall/app/chrome.dart';
import 'package:xmu_rollcall/core/theme/app_tokens.dart';
import 'package:xmu_rollcall/features/auth/auth_controller.dart';
import 'package:xmu_rollcall/features/rollcall/rollcall_account.dart';
import 'gpa_simulator_page.dart';
import 'grade_models.dart';
import 'grade_providers.dart';

class GpaPage extends ConsumerStatefulWidget {
  const GpaPage({super.key, this.embedded = false});
  final bool embedded;
  @override
  ConsumerState<GpaPage> createState() => _GpaPageState();
}

class _GpaPageState extends ConsumerState<GpaPage> {
  final _excluded = <String>{};
  int? _uid;
  String? _term, _error;
  GradeRange _range = GradeRange.all;
  final _years = <int>{};
  int _recentCount = 2;
  bool _excludeGeneral = false;
  bool _refreshing = false;
  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final auth = ref.watch(authControllerProvider);
    final uid = ref.watch(selectedRollcallAccountProvider) ?? auth.profile?.id;
    if (_uid != uid) {
      _uid = uid;
      _term = null;
      _years.clear();
      _range = GradeRange.all;
      _recentCount = 2;
      _excludeGeneral = false;
      _refreshing = false;
      _error = null;
      _excluded.clear();
    }
    final data = auth.isSignedIn ? ref.watch(gradeSnapshotProvider) : null;
    final actions = <Widget>[
      if (auth.isSignedIn && data?.hasValue == true)
        AppIconButton(
          key: const ValueKey('gpa-simulator-entry'),
          tooltip: '模拟试算',
          icon: const Icon(AppIcons.calculator, size: 18),
          onPressed: () => showAppAdaptiveModal<void>(
            context: context,
            title: 'GPA 模拟试算',
            desktopMaxWidth: 640,
            expandBody: true,
            builder: (_) => GpaSimulatorPage(
              embedded: true,
              initialExcludeGeneral: _excludeGeneral,
              initialExcludedIds: Set<String>.from(_excluded),
            ),
          ),
        ),
      AppActionMenu<String>(
        tooltip: '更多 GPA 操作',
        selectedValue: _excludeGeneral ? 'exclude-general' : null,
        actions: [
          if (auth.isSignedIn) ...[
            AppMenuAction(
              'refresh',
              _refreshing ? '正在更新成绩…' : '更新成绩',
              icon: AppIcons.refresh,
              subtitle: data?.valueOrNull == null
                  ? '尚无成功更新时间'
                  : '上次更新 ${data!.valueOrNull!.at.toLocal().toString().substring(0, 16)}',
            ),
            if (data?.hasValue == true)
              const AppMenuAction(
                'exclude-general',
                '排除通识课程',
                icon: AppIcons.filter,
              ),
          ],
          const AppMenuAction('rules', '计算规则', icon: AppIcons.info),
        ],
        onSelected: (action) {
          switch (action) {
            case 'refresh':
              _refresh(uid);
            case 'exclude-general':
              setState(() => _excludeGeneral = !_excludeGeneral);
            case 'rules':
              _showRules(
                graduate: data?.valueOrNull?.education == 'graduate',
              );
          }
        },
      ),
    ];
    final body = !auth.isSignedIn
        ? const EmptyHint(
              icon: AppIcons.person,
              title: '请先登录',
              detail: '成绩使用当前选中账号的教务会话',
            )
          : data!.when(
              skipLoadingOnReload: data.hasValue,
              skipLoadingOnRefresh: data.hasValue,
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (error, _) => EmptyHint(
                icon: AppIcons.document,
                title: '暂时无法读取成绩',
                detail: error is FormatException
                    ? error.message
                    : '请稍后重试，或重新登录当前账号以连接教务',
                action: FilledButton(
                  onPressed: () => ref.invalidate(gradeSnapshotProvider),
                  child: const Text('重试'),
                ),
              ),
              data: (snapshot) {
                final terms = gradeTerms(snapshot.records);
                final years = gradeYears(snapshot.records);
                final selectedYears = _years.intersection(years.toSet());
                final effectiveTerm = terms.contains(_term)
                    ? _term
                    : terms.firstOrNull;
                final recentCount = terms.isEmpty
                    ? 1
                    : _recentCount.clamp(1, terms.length);
                final visible = selectGradeRange(
                  snapshot.records,
                  range: _range,
                  years: selectedYears,
                  term: effectiveTerm,
                  recentCount: recentCount,
                );
                final scopeLabel = switch (_range) {
                  GradeRange.all => '全部成绩',
                  GradeRange.year =>
                    years.isEmpty
                        ? '暂无学年'
                        : selectedYears.isEmpty
                        ? '请选择学年'
                        : (selectedYears.toList()..sort())
                              .map((y) => '$y—${y + 1}学年')
                              .join('、'),
                  GradeRange.recent =>
                    terms.isEmpty ? '暂无学期' : '最近 $recentCount 个有成绩的学期',
                  GradeRange.term =>
                    effectiveTerm == null ? '暂无学期' : _termLabel(effectiveTerm),
                };
                final included = visible
                    .where(
                      (r) =>
                          r.eligible &&
                          !_excluded.contains(r.id) &&
                          !(_excludeGeneral && r.generalEducation),
                    )
                    .toList();
                final summary = calculateGpa(included);
                final filters = Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    LayoutBuilder(
                      builder: (context, bounds) {
                        final segments = AppSegmentedControl<GradeRange>(
                          key: const ValueKey('grade-range'),
                          trackOnTouch: true,
                          expanded: true,
                          value: _range,
                          segments: const [
                            AppSegment(value: GradeRange.all, label: '总绩点'),
                            AppSegment(value: GradeRange.year, label: '学年'),
                            AppSegment(value: GradeRange.recent, label: '近学期'),
                            AppSegment(value: GradeRange.term, label: '学期'),
                          ],
                          onChanged: (r) => setState(() {
                            _range = r;
                            if (r == GradeRange.year &&
                                selectedYears.isEmpty &&
                                years.isNotEmpty) {
                              _years.add(years.first);
                            }
                          }),
                        );
                        if (widget.embedded) {
                          return Row(
                            children: [
                              if (bounds.maxWidth >= 600) ...[
                                SizedBox(width: 340, child: segments),
                                const Spacer(),
                              ] else ...[
                                Expanded(child: segments),
                                const SizedBox(width: AppSpace.xs),
                              ],
                              ...actions,
                            ],
                          );
                        }
                        return Align(
                          alignment: Alignment.centerLeft,
                          child: SizedBox(
                            width: bounds.maxWidth >= 600
                                ? 340
                                : bounds.maxWidth,
                            child: segments,
                          ),
                        );
                      },
                    ),
                    if (_range == GradeRange.year && years.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      LayoutBuilder(
                        builder: (context, bounds) {
                          final itemWidth =
                              184 *
                              MediaQuery.textScalerOf(context).scale(14) /
                              14;
                          return Wrap(
                            spacing: 8,
                            runSpacing: 6,
                            children: [
                              for (final y in years)
                                SizedBox(
                                  width: bounds.maxWidth < itemWidth
                                      ? bounds.maxWidth
                                      : itemWidth,
                                  child: AppCheckboxRow(
                                    key: ValueKey('grade-year-$y'),
                                    label: '$y—${y + 1}学年',
                                    value: selectedYears.contains(y),
                                    onChanged: (v) => setState(
                                      () =>
                                          v ? _years.add(y) : _years.remove(y),
                                    ),
                                  ),
                                ),
                            ],
                          );
                        },
                      ),
                    ],
                    if (_range == GradeRange.recent && terms.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      _RecentTermCount(
                        key: const ValueKey('grade-recent'),
                        value: recentCount,
                        maximum: terms.length,
                        onChanged: (n) => setState(() => _recentCount = n),
                      ),
                    ],
                    if (_range == GradeRange.term && effectiveTerm != null) ...[
                      const SizedBox(height: 12),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: AppShellSelect<String>(
                          key: const ValueKey('grade-term'),
                          plain: true,
                          compact: false,
                          semanticLabel: '选择学期',
                          width: 210,
                          value: effectiveTerm,
                          items: terms,
                          labelOf: _termLabel,
                          onChanged: (t) => setState(() => _term = t),
                        ),
                      ),
                    ],
                  ],
                );
                final overview = AppGlassSurface(
                  key: const ValueKey('grade-calculation'),
                  hero: true,
                  blur: 0,
                  opacity: 1,
                  padding: EdgeInsets.all(
                    AppMobileUi.useTouchChrome(context) ? 20 : 24,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _summaryContent(
                        context,
                        summary,
                        scopeLabel,
                        visible,
                        included,
                      ),
                      if (_error != null ||
                          ref.read(gradeSnapshotProvider.notifier).warning !=
                              null) ...[
                        const SizedBox(height: 12),
                        Text(
                          _error ??
                              ref.read(gradeSnapshotProvider.notifier).warning!,
                          style: Theme.of(
                            context,
                          ).textTheme.bodySmall?.copyWith(color: p.danger),
                        ),
                      ],
                    ],
                  ),
                );
                final courses = Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Wrap(
                      key: const ValueKey('grade-course-heading'),
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 12,
                      runSpacing: 4,
                      children: [
                        Text(
                          '课程明细',
                          style: Theme.of(context).textTheme.bodyMedium
                              ?.copyWith(
                                fontSize: 16,
                                fontWeight: FontWeight.w600,
                              ),
                        ),
                        Text(
                          '已选 ${included.length} 门 / 可计 ${visible.where((r) => r.eligible).length} 门',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                        if (_excluded.isNotEmpty || _excludeGeneral)
                          AppTextLink(
                            '恢复默认选择',
                            onPressed: () => setState(() {
                              _excluded.clear();
                              _excludeGeneral = false;
                            }),
                          ),
                      ],
                    ),
                    if (visible.isEmpty) ...[
                      const SizedBox(height: 12),
                      Panel(
                        key: const ValueKey('grade-empty-panel'),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 24,
                          vertical: 36,
                        ),
                        child: Center(
                          child: Text(
                            snapshot.records.isEmpty
                                ? snapshot.education == 'graduate'
                                      ? '教务查询成功，暂未发布成绩；出分后可手动刷新'
                                      : '暂无已公布成绩'
                                : _range == GradeRange.year &&
                                      selectedYears.isEmpty
                                ? '选择学年后查看课程与 GPA'
                                : '当前范围暂无成绩',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: p.muted, fontSize: 13),
                          ),
                        ),
                      ),
                    ] else
                      for (final term in [
                        ...gradeTerms(visible),
                        if (visible.any((r) => r.term.isEmpty)) '',
                      ]) ...[
                        const SizedBox(height: 12),
                        Panel(
                          key: ValueKey('grade-term-group-$term'),
                          padding: EdgeInsets.zero,
                          child: Column(
                            children: [
                              Padding(
                                padding: const EdgeInsets.fromLTRB(
                                  16,
                                  16,
                                  16,
                                  12,
                                ),
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        _termLabel(term),
                                        style: TextStyle(
                                          fontSize: 13,
                                          color: p.ink,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                    Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.end,
                                      children: [
                                        Text(
                                          'GPA ${calculateGpa(included.where((r) => r.term == term)).gpa?.toStringAsFixed(2) ?? '—'}',
                                          style: TextStyle(
                                            color: p.dataAccent,
                                            fontSize: 13,
                                            fontWeight: FontWeight.w600,
                                            fontFeatures: const [
                                              FontFeature.tabularFigures(),
                                            ],
                                          ),
                                        ),
                                        const SizedBox(height: 4),
                                        Text(
                                          '${visible.where((r) => r.term == term).length} 门',
                                          style: TextStyle(
                                            color: p.muted,
                                            fontSize: 12,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                              for (final (index, row)
                                  in visible
                                      .where((r) => r.term == term)
                                      .indexed) ...[
                                if (index > 0)
                                  Divider(
                                    height: 1,
                                    indent: 60,
                                    endIndent: 16,
                                    color: p.border,
                                  ),
                                _GradeCourseRow(
                                  key: ValueKey('grade-${row.id}'),
                                  row: row,
                                  selected:
                                      row.eligible &&
                                      !_excluded.contains(row.id) &&
                                      !(_excludeGeneral &&
                                          row.generalEducation),
                                  excludedGeneral:
                                      row.eligible &&
                                      _excludeGeneral &&
                                      row.generalEducation,
                                  onChanged:
                                      row.eligible &&
                                          !(_excludeGeneral &&
                                              row.generalEducation)
                                      ? (value) => setState(
                                          () => value
                                              ? _excluded.remove(row.id)
                                              : _excluded.add(row.id),
                                        )
                                      : null,
                                ),
                              ],
                            ],
                          ),
                        ),
                      ],
                  ],
                );
                return AppPageViewport(
                  maxWidth: AppLayout.workspaceMaxWidth,
                  builder: (context, contentInsets) => ListView(
                    padding:
                        contentInsets +
                        EdgeInsets.fromLTRB(
                          AppSpace.pageXOf(context),
                          widget.embedded ? AppSpace.md : 12,
                          AppSpace.pageXOf(context),
                          24,
                        ),
                    children: [
                      filters,
                      const SizedBox(height: 24),
                      LayoutBuilder(
                        builder: (context, bounds) => bounds.maxWidth >= 760
                            ? Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Expanded(flex: 7, child: overview),
                                  const SizedBox(width: 24),
                                  Expanded(flex: 13, child: courses),
                                ],
                              )
                            : Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  overview,
                                  const SizedBox(height: 24),
                                  courses,
                                ],
                              ),
                      ),
                    ],
                  ),
                );
              },
            );
    if (widget.embedded) {
      return body;
    }
    return SubpageScaffold(
      title: 'GPA 计算器',
      actions: actions,
      body: body,
    );
  }

  Future<void> _refresh(int? uid) async {
    if (_refreshing) return;
    setState(() {
      _refreshing = true;
      _error = null;
    });
    try {
      await ref.read(gradeSnapshotProvider.notifier).refresh();
    } catch (_) {
      if (mounted &&
          (ref.read(selectedRollcallAccountProvider) ??
                  ref.read(authControllerProvider).profile?.id) ==
              uid) {
        setState(() => _error = '更新失败，请稍后重试；已有成绩仍保留');
      }
    } finally {
      if (mounted &&
          (ref.read(selectedRollcallAccountProvider) ??
                  ref.read(authControllerProvider).profile?.id) ==
              uid) {
        setState(() => _refreshing = false);
      }
    }
  }

  Widget _summaryContent(
    BuildContext context,
    ({double credits, double? gpa, double? average}) summary,
    String scope,
    List<GradeRecord> visible,
    List<GradeRecord> included,
  ) {
    final p = AppPalette.of(context);
    final gpaValue = summary.gpa?.toStringAsFixed(2) ?? '—';
    final primary = AppMetric(
      value: gpaValue,
      label: '加权 GPA',
      valueSize: AppMobileUi.useTouchChrome(context) ? 46 : 56,
      valueColor: summary.gpa == null ? p.muted : p.ink,
    );
    final secondary = Row(
      children: [
        Expanded(
          child: AppMetric(
            label: '加权均分',
            valueSize: 28,
            inset: true,
            value: summary.average?.toStringAsFixed(2) ?? '—',
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: AppMetric(
            label: '计入学分',
            valueSize: 28,
            inset: true,
            value: summary.credits.toStringAsFixed(1),
          ),
        ),
      ],
    );
    final touch = AppMobileUi.useTouchChrome(context);
    final scopeBadge = Container(
      key: const ValueKey('grade-scope-badge'),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
      decoration: BoxDecoration(
        color: p.subWell,
        borderRadius: BorderRadius.circular(AppRadii.control),
        border: Border.all(color: p.subWellRim),
      ),
      child: Text(
        scope,
        textAlign: TextAlign.end,
        style: TextStyle(
          color: p.primary,
          fontSize: 12,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
    final count = Text(
      '已计入 ${included.length} 门课程',
      key: const ValueKey('grade-included-count'),
      textAlign: touch ? TextAlign.end : TextAlign.start,
      style: TextStyle(color: p.muted, fontSize: 13),
    );
    return Column(
      key: const ValueKey('grade-summary'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (touch)
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              primary,
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [scopeBadge, const SizedBox(height: 10), count],
                ),
              ),
            ],
          )
        else ...[
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Text('加权 GPA', style: TextStyle(color: p.muted, fontSize: 12)),
              const SizedBox(width: 8),
              Expanded(
                child: Align(
                  alignment: Alignment.centerRight,
                  child: scopeBadge,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            gpaValue,
            style: TextStyle(
              color: summary.gpa == null ? p.muted : p.ink,
              fontSize: 56,
              height: 1.25,
              fontWeight: FontWeight.w600,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          const SizedBox(height: 10),
          count,
        ],
        const SizedBox(height: 20),
        if (!touch) ...[
          Divider(height: 1, color: p.heroRim),
          const SizedBox(height: 20),
        ],
        secondary,
        if (!touch &&
            gradeTerms(
                  visible,
                ).where((t) => GradeTerm.parse(t) != null).length >
                1) ...[
          const SizedBox(height: 24),
          _SemesterGpaChart(visible: visible, included: included),
        ],
      ],
    );
  }

  Future<void> _showRules({required bool graduate}) async {
    Widget body(BuildContext context) => ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.all(20),
      children: [
        SettingsSection(
          padTop: false,
          hasLeading: false,
          header: '计算方式',
          children: const [
            Padding(
              padding: EdgeInsets.all(16),
              child: Text('平均绩点 = Σ（课程绩点 × 学分）÷ Σ学分'),
            ),
            Padding(
              padding: EdgeInsets.all(16),
              child: Text('加权平均分 = Σ（成绩 × 学分）÷ Σ学分'),
            ),
          ],
        ),
        const SettingsSection(
          hasLeading: false,
          header: '课程范围',
          children: [
            Padding(padding: EdgeInsets.all(16), child: Text('只计入已勾选的课程。')),
          ],
        ),
        const SizedBox(height: 20),
        _rules(context, graduate: graduate),
      ],
    );
    if (AppMobileUi.useTouchChrome(context)) {
      await AppPageRoutes.push(
        context,
        Builder(
          builder: (context) =>
              SubpageScaffold(title: '计算规则', body: body(context)),
        ),
      );
    } else {
      await showDialog<void>(
        context: context,
        builder: (context) => AppDialogFrame(
          maxWidth: 480,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(context).height * .82,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 16, 16, 0),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          '计算规则',
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                      ),
                      const AppSheetCloseButton(),
                    ],
                  ),
                ),
                Flexible(child: body(context)),
              ],
            ),
          ),
        ),
      );
    }
  }

  Widget _rules(BuildContext context, {bool graduate = false}) {
    final p = AppPalette.of(context);
    return SettingsSection(
      padTop: false,
      hasLeading: false,
      children: [
        AppDisclosure(
          title: '计算规则与来源',
          subtitle: graduate
              ? '按教务绩点与学分加权，缺少有效绩点的课程不计入'
              : '两级制及 N/A 不计入；0 绩点和每次修读成绩按教务规则计入',
          children: [
            Text(
              graduate
                  ? '研究生成绩使用独立教务应用，GPA 按教务返回的绩点值（JDZ）与学分加权；不使用本科分数或字母等级换算表。缺少有效绩点的课程不计入 GPA。\n刚入学、成绩尚未发布时，成功查询可以返回空列表，出分后可手动刷新。当前结果是本机试算，正式成绩及认定以研究生教务为准。'
                  : '依据厦大教〔2022〕8号本科生成绩管理办法：GPA = Σ（课程绩点 × 学分）÷ Σ计入学分。优先使用教务绩点，荣誉课程保留教务值，不自行用分数推算。每次修读均计入，不只取最高分。\n'
                        '两级制 P/NP、免修 EX、缓考 DF、退课 W 和教务标记 N/A 不计入；百分制或等级制的 F/0 绩点计入。\n'
                        '通识课程不按名称一概排除：有有效教务绩点时默认计入，N/A 自动排除；未获认定的任意选修课不计入。学院评奖等另有口径时，可用“排除通识课程”或逐门勾选调整。\n'
                        '加权均分使用数值成绩；字母等级按校方表2的对应分数计算。当前结果为本机试算，正式排名以教务及学院认定为准。',
              style: TextStyle(fontSize: 12, color: p.muted, height: 1.7),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 16,
              runSpacing: 8,
              children: [
                if (graduate)
                  AppTextLink(
                    '研究生成绩管理文件',
                    onPressed: () => launchUrl(
                      Uri.parse('https://med.xmu.edu.cn/info/1167/5734.htm'),
                      mode: LaunchMode.externalApplication,
                    ),
                  ),
                if (!graduate)
                  AppTextLink(
                    '本科生成绩管理办法',
                    onPressed: () => launchUrl(
                      Uri.parse('https://gk.xmu.edu.cn/info/1065/25331.htm'),
                      mode: LaunchMode.externalApplication,
                    ),
                  ),
                if (!graduate)
                  AppTextLink(
                    '学分认定与转换办法',
                    onPressed: () => launchUrl(
                      Uri.parse('https://life.xmu.edu.cn/info/1058/1030.htm'),
                      mode: LaunchMode.externalApplication,
                    ),
                  ),
              ],
            ),
          ],
        ),
      ],
    );
  }

  String _termLabel(String term) =>
      GradeTerm.parse(term)?.label ?? (term.isEmpty ? '未标注学期' : term);
}

/// A count is adjusted in place so the result stays visible during comparison.
class _RecentTermCount extends StatelessWidget {
  const _RecentTermCount({
    super.key,
    required this.value,
    required this.maximum,
    required this.onChanged,
  });

  final int value;
  final int maximum;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    return Wrap(
      spacing: 16,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('最近'),
            const SizedBox(width: 10),
            DecoratedBox(
              decoration: BoxDecoration(
                color: p.sidebar,
                borderRadius: BorderRadius.circular(AppRadii.button),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  AppIconButton(
                    key: const ValueKey('grade-recent-less'),
                    tooltip: '减少学期',
                    icon: const Icon(AppIcons.subtract, size: 16),
                    onPressed: value > 1 ? () => onChanged(value - 1) : null,
                  ),
                  Semantics(
                    label: '最近学期数量',
                    value: '$value 个学期',
                    liveRegion: true,
                    child: ExcludeSemantics(
                      child: SizedBox(
                        width: 36,
                        child: Text(
                          '$value',
                          key: const ValueKey('grade-recent-value'),
                          textAlign: TextAlign.center,
                          style: Theme.of(context).textTheme.bodyMedium
                              ?.copyWith(fontWeight: FontWeight.w600),
                        ),
                      ),
                    ),
                  ),
                  AppIconButton(
                    key: const ValueKey('grade-recent-more'),
                    tooltip: '增加学期',
                    icon: const Icon(AppIcons.add, size: 16),
                    onPressed: value < maximum
                        ? () => onChanged(value + 1)
                        : null,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            const Text('个学期'),
          ],
        ),
        Text(
          '按有成绩的学期倒序选取，含夏季及短学期',
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
    );
  }
}

/// A zero-based comparison of the selected courses in each visible semester.
/// No fixed maximum GPA is assumed across undergraduate/graduate scales.
class _SemesterGpaChart extends StatelessWidget {
  const _SemesterGpaChart({required this.visible, required this.included});
  final List<GradeRecord> visible, included;
  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final available = gradeTerms(
      visible,
    ).where((t) => GradeTerm.parse(t) != null).toList();
    final terms = available.take(6).toList().reversed.toList();
    final periods = terms.map((t) => GradeTerm.parse(t)!).toList();
    final values = [
      for (final term in terms)
        calculateGpa(included.where((r) => r.term == term)).gpa,
    ];
    final maximum = values.fold<double>(
      1,
      (v, n) => n != null && n > v ? n : v,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          available.length > 6 ? '最近6学期 GPA' : '学期 GPA',
          style: TextStyle(color: p.muted, fontSize: 12),
        ),
        const SizedBox(height: 10),
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            for (var i = 0; i < terms.length; i++)
              Expanded(
                child: Tooltip(
                  message:
                      '${GradeTerm.parse(terms[i])?.label ?? terms[i]}  ${values[i]?.toStringAsFixed(2) ?? '未计入'}',
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SizedBox(
                        height: 56,
                        child: Align(
                          alignment: Alignment.bottomCenter,
                          child: Container(
                            width: 24,
                            height: (values[i] ?? 0) / maximum * 56,
                            decoration: BoxDecoration(
                              color: i == terms.length - 1
                                  ? p.dataAccent
                                  : p.dataAccent.withValues(alpha: .7),
                              borderRadius: const BorderRadius.vertical(
                                top: Radius.circular(4),
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        '${(periods[i].part == 1 ? periods[i].year : periods[i].year + 1).toString().substring(2)}${switch (periods[i].part) {
                          1 => '秋',
                          2 => '春',
                          3 => '夏',
                          _ => '短',
                        }}',
                        style: TextStyle(color: p.muted, fontSize: 11),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }
}

class _GradeCourseRow extends StatelessWidget {
  const _GradeCourseRow({
    super.key,
    required this.row,
    required this.selected,
    required this.excludedGeneral,
    required this.onChanged,
  });
  final GradeRecord row;
  final bool selected, excludedGeneral;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    return AppHoverSurface(
      outlined: false,
      focusable: false,
      borderRadius: BorderRadius.zero,
      backgroundColor: Colors.transparent,
      quiet: true,
      padding: const EdgeInsets.fromLTRB(6, 12, 16, 12),
      onTap: onChanged == null ? null : () => onChanged!(!selected),
      child: Row(
        children: [
          TooltipVisibility(
            visible: false,
            child: AppCheckbox(
              value: selected,
              label: '${row.title}，${row.score}，计入 GPA',
              onChanged: onChanged,
            ),
          ),
          const SizedBox(width: 4),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AppTruncatedText(
                  row.title,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                    color: p.ink,
                  ),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 10,
                  runSpacing: 4,
                  children: [
                    Text(
                      '${row.credits} 学分',
                      style: TextStyle(fontSize: 12, color: p.muted),
                    ),
                    if (row.category.isNotEmpty)
                      Text(
                        row.category,
                        style: TextStyle(fontSize: 12, color: p.muted),
                      ),
                  ],
                ),
                if (row.exclusionReason != null || excludedGeneral) ...[
                  const SizedBox(height: 4),
                  Text(
                    row.exclusionReason ?? '已按自选口径排除通识课程',
                    style: TextStyle(fontSize: 12, color: p.muted),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 12),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                row.score,
                style: TextStyle(
                  color: p.ink,
                  fontSize: 20,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                row.points == null
                    ? '无绩点'
                    : '绩点 ${row.points!.toStringAsFixed(2)}',
                style: TextStyle(color: p.muted, fontSize: 11),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
