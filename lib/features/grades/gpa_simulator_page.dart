import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:xmu_rollcall/app/app_dialogs.dart';
import 'package:xmu_rollcall/app/chrome.dart';
import 'package:xmu_rollcall/core/theme/app_tokens.dart';
import 'package:xmu_rollcall/features/auth/auth_controller.dart';
import 'package:xmu_rollcall/features/rollcall/rollcall_account.dart';
import 'gpa_simulator.dart';
import 'grade_models.dart';
import 'grade_providers.dart';

class GpaSimulatorPage extends ConsumerStatefulWidget {
  const GpaSimulatorPage({
    super.key,
    this.initialExcludeGeneral = false,
    this.initialExcludedIds = const {},
    this.embedded = false,
  });

  final bool initialExcludeGeneral;
  final Set<String> initialExcludedIds;
  final bool embedded;

  @override
  ConsumerState<GpaSimulatorPage> createState() => _GpaSimulatorPageState();
}

class _GpaSimulatorPageState extends ConsumerState<GpaSimulatorPage> {
  final _titleController = TextEditingController();
  final _creditsController = TextEditingController(text: '2');
  final _scoreController = TextEditingController();
  final _pointsController = TextEditingController();

  int? _uid;
  int _nextCourseSeq = 1;
  bool _excludeGeneral = false;
  late Set<String> _excludedIds;
  GpaSimulationState _simulation = const GpaSimulationState();
  SimulatedScoreInputMode _inputMode = SimulatedScoreInputMode.score;
  String _selectedLetter = 'A-';
  String? _formError;

  @override
  void initState() {
    super.initState();
    _excludeGeneral = widget.initialExcludeGeneral;
    _excludedIds = Set<String>.from(widget.initialExcludedIds);
  }

  @override
  void dispose() {
    _titleController.dispose();
    _creditsController.dispose();
    _scoreController.dispose();
    _pointsController.dispose();
    super.dispose();
  }

  void _resetSimulation() {
    setState(() {
      _simulation = _simulation.reset();
      _formError = null;
    });
  }

  void _addCourse({required bool graduate}) {
    final credits = double.tryParse(_creditsController.text.trim());
    if (credits == null || !credits.isFinite || credits <= 0 || credits > 30) {
      setState(() => _formError = '请输入大于 0 的有效学分');
      return;
    }

    final effectiveMode = graduate
        ? SimulatedScoreInputMode.points
        : _inputMode;
    double? numericScore;
    String? letterGrade;
    double? explicitPoints;

    switch (effectiveMode) {
      case SimulatedScoreInputMode.score:
        final parsed = double.tryParse(_scoreController.text.trim());
        if (parsed == null || !parsed.isFinite || parsed < 0 || parsed > 100) {
          setState(() => _formError = '请输入 0 到 100 之间的预计分数');
          return;
        }
        numericScore = parsed;
      case SimulatedScoreInputMode.grade:
        letterGrade = _selectedLetter;
      case SimulatedScoreInputMode.points:
        final parsed = double.tryParse(_pointsController.text.trim());
        if (parsed == null || !parsed.isFinite || parsed < 0 || parsed > 5) {
          setState(() => _formError = '请输入 0 到 5 之间的预计绩点');
          return;
        }
        explicitPoints = parsed;
    }

    final rawTitle = _titleController.text.trim();
    final seq = _nextCourseSeq++;
    final course = SimulatedCourse(
      id: 'sim-$seq',
      title: rawTitle.isEmpty ? '预计课程 $seq' : rawTitle,
      credits: credits,
      numericScore: numericScore,
      letterGrade: letterGrade,
      explicitPoints: explicitPoints,
    );

    setState(() {
      _simulation = _simulation.withAddedCourse(course);
      _formError = null;
      _titleController.clear();
      _scoreController.clear();
      _pointsController.clear();
    });
  }

  Future<void> _editExistingCourse(
    GradeRecord record, {
    required bool graduate,
  }) async {
    final current = _simulation.overrides[record.id];
    final edited = await _showScoreEditDialog(
      title: record.title,
      subtitle: '原成绩 ${record.score}  学分 ${_formatCredits(record.credits)}',
      graduate: graduate,
      initialScore: current?.numericScore ?? record.numericScore,
      initialLetter: current?.letterGrade,
      initialPoints: current?.explicitPoints ?? record.points,
    );
    if (edited == null || !mounted) return;
    setState(() {
      _simulation = _simulation.withOverride(record.id, edited);
    });
  }

  Future<void> _editAddedCourse(
    SimulatedCourse course, {
    required bool graduate,
  }) async {
    final edited = await _showScoreEditDialog(
      title: course.title,
      subtitle: '学分 ${_formatCredits(course.credits)}',
      graduate: graduate,
      initialScore: course.numericScore,
      initialLetter: course.letterGrade,
      initialPoints: course.explicitPoints,
    );
    if (edited == null || !mounted) return;
    setState(() {
      _simulation = _simulation.withUpdatedAddedCourse(
        SimulatedCourse(
          id: course.id,
          title: course.title,
          credits: course.credits,
          numericScore: edited.numericScore,
          letterGrade: edited.letterGrade,
          explicitPoints: edited.explicitPoints,
          generalEducation: course.generalEducation,
        ),
      );
    });
  }

  Future<SimulatedCourseOverride?> _showScoreEditDialog({
    required String title,
    required String subtitle,
    required bool graduate,
    double? initialScore,
    String? initialLetter,
    double? initialPoints,
  }) {
    var mode = graduate
        ? SimulatedScoreInputMode.points
        : initialLetter != null
        ? SimulatedScoreInputMode.grade
        : initialPoints != null && initialScore == null
        ? SimulatedScoreInputMode.points
        : SimulatedScoreInputMode.score;
    var letter = initialLetter ?? 'A-';
    final scoreCtrl = TextEditingController(
      text: initialScore == null ? '' : _formatScoreValue(initialScore),
    );
    final pointsCtrl = TextEditingController(
      text: initialPoints == null ? '' : initialPoints.toStringAsFixed(2),
    );
    String? error;

    return showDialog<SimulatedCourseOverride>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setModalState) {
          final p = AppPalette.of(context);
          final previewPoints = switch (mode) {
            SimulatedScoreInputMode.score =>
              double.tryParse(scoreCtrl.text.trim()) != null
                  ? xmuUndergraduatePointsForScore(
                      double.parse(scoreCtrl.text.trim()),
                    )
                  : null,
            SimulatedScoreInputMode.grade => xmuUndergraduatePointsForLetter(
              letter,
            ),
            SimulatedScoreInputMode.points => double.tryParse(
              pointsCtrl.text.trim(),
            ),
          };
          return AppDialogFrame(
            maxWidth: 420,
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            AppTruncatedText(
                              title,
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                            const SizedBox(height: 4),
                            Text(
                              subtitle,
                              style: TextStyle(fontSize: 12, color: p.muted),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      const AppSheetCloseButton(),
                    ],
                  ),
                  const SizedBox(height: 16),
                  if (!graduate) ...[
                    AppSegmentedControl<SimulatedScoreInputMode>(
                      expanded: true,
                      compact: true,
                      value: mode,
                      segments: const [
                        AppSegment(
                          value: SimulatedScoreInputMode.score,
                          label: '百分制',
                        ),
                        AppSegment(
                          value: SimulatedScoreInputMode.grade,
                          label: '等级',
                        ),
                        AppSegment(
                          value: SimulatedScoreInputMode.points,
                          label: '绩点',
                        ),
                      ],
                      onChanged: (next) => setModalState(() {
                        mode = next;
                        error = null;
                      }),
                    ),
                    const SizedBox(height: 12),
                  ],
                  if (mode == SimulatedScoreInputMode.score)
                    TextField(
                      key: const ValueKey('sim-dialog-score'),
                      controller: scoreCtrl,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: const InputDecoration(
                        labelText: '预计百分制成绩',
                        hintText: '0 到 100',
                      ),
                      onChanged: (_) => setModalState(() => error = null),
                    )
                  else if (mode == SimulatedScoreInputMode.grade)
                    AppShellSelect<String>(
                      key: const ValueKey('sim-dialog-grade'),
                      plain: true,
                      compact: false,
                      semanticLabel: '选择预计等级',
                      value: letter,
                      items: xmuLetterGrades,
                      labelOf: (item) =>
                          '$item  绩点 ${xmuUndergraduatePointsForLetter(item)?.toStringAsFixed(1) ?? '—'}',
                      onChanged: (next) => setModalState(() {
                        letter = next;
                        error = null;
                      }),
                    )
                  else
                    TextField(
                      key: const ValueKey('sim-dialog-points'),
                      controller: pointsCtrl,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: const InputDecoration(
                        labelText: '预计绩点',
                        hintText: '如 3.7',
                      ),
                      onChanged: (_) => setModalState(() => error = null),
                    ),
                  if (previewPoints != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      '预计计入绩点 ${previewPoints.toStringAsFixed(2)}',
                      style: TextStyle(fontSize: 12, color: p.muted),
                    ),
                  ],
                  if (error != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      error!,
                      style: TextStyle(fontSize: 12, color: p.danger),
                    ),
                  ],
                  const SizedBox(height: 16),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      AppButton(
                        label: '取消',
                        kind: AppButtonKind.quiet,
                        compact: true,
                        onPressed: () => Navigator.of(context).pop(),
                      ),
                      const SizedBox(width: 8),
                      AppButton(
                        key: const ValueKey('sim-dialog-confirm'),
                        label: '应用模拟',
                        compact: true,
                        onPressed: () {
                          switch (mode) {
                            case SimulatedScoreInputMode.score:
                              final parsed = double.tryParse(
                                scoreCtrl.text.trim(),
                              );
                              if (parsed == null ||
                                  !parsed.isFinite ||
                                  parsed < 0 ||
                                  parsed > 100) {
                                setModalState(
                                  () => error = '请输入 0 到 100 之间的分数',
                                );
                                return;
                              }
                              Navigator.of(context).pop(
                                SimulatedCourseOverride(numericScore: parsed),
                              );
                            case SimulatedScoreInputMode.grade:
                              Navigator.of(context).pop(
                                SimulatedCourseOverride(letterGrade: letter),
                              );
                            case SimulatedScoreInputMode.points:
                              final parsed = double.tryParse(
                                pointsCtrl.text.trim(),
                              );
                              if (parsed == null ||
                                  !parsed.isFinite ||
                                  parsed < 0 ||
                                  parsed > 5) {
                                setModalState(
                                  () => error = '请输入 0 到 5 之间的绩点',
                                );
                                return;
                              }
                              Navigator.of(context).pop(
                                SimulatedCourseOverride(explicitPoints: parsed),
                              );
                          }
                        },
                      ),
                    ],
                  ),
                ],
              ),
            ),
          );
        },
      ),
    ).whenComplete(() {
      scoreCtrl.dispose();
      pointsCtrl.dispose();
    });
  }

  @override
  Widget build(BuildContext context) {
    final auth = ref.watch(authControllerProvider);
    final uid = ref.watch(selectedRollcallAccountProvider) ?? auth.profile?.id;
    if (_uid != uid) {
      _uid = uid;
      _simulation = const GpaSimulationState();
      _formError = null;
      _excludedIds = Set<String>.from(widget.initialExcludedIds);
      _excludeGeneral = widget.initialExcludeGeneral;
    }
    final data = auth.isSignedIn ? ref.watch(gradeSnapshotProvider) : null;

    final body = !auth.isSignedIn
        ? const EmptyHint(
            icon: AppIcons.person,
            title: '请先登录',
            detail: '模拟试算基于当前选中账号的已读取成绩',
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
                  : '请先返回成绩页刷新数据后再试算',
              action: AppButton(
                label: '重试',
                onPressed: () => ref.invalidate(gradeSnapshotProvider),
              ),
            ),
            data: (snapshot) {
              final graduate = snapshot.education == 'graduate';
              final result = computeSimulatedGpa(
                snapshot.records,
                _simulation,
                graduate: graduate,
                excludeGeneral: _excludeGeneral,
                excludedIds: _excludedIds,
              );
              final eligibleRecords = snapshot.records
                  .where(
                    (r) =>
                        r.eligible &&
                        !_excludedIds.contains(r.id) &&
                        !(_excludeGeneral && r.generalEducation),
                  )
                  .toList();

              final overviewCard = _buildOverviewCard(
                context,
                result,
                graduate: graduate,
              );
              final addFormCard = _buildAddCourseCard(
                context,
                graduate: graduate,
              );
              final rightContent = _buildCoursesColumn(
                context,
                eligibleRecords: eligibleRecords,
                graduate: graduate,
              );

              return AppPageViewport(
                maxWidth: AppLayout.workspaceMaxWidth,
                builder: (context, contentInsets) => LayoutBuilder(
                  builder: (context, bounds) {
                    final wide = bounds.maxWidth >= 840;
                    final padding = widget.embedded
                        ? const EdgeInsets.fromLTRB(20, 14, 20, 20)
                        : contentInsets +
                              EdgeInsets.fromLTRB(
                                AppSpace.pageXOf(context),
                                12,
                                AppSpace.pageXOf(context),
                                24,
                              );
                    final resetRow = widget.embedded && _simulation.hasChanges
                        ? Padding(
                            padding: const EdgeInsets.only(bottom: 12),
                            child: Align(
                              alignment: Alignment.centerRight,
                              child: AppButton(
                                key: const ValueKey('sim-reset-button'),
                                label: '重置模拟',
                                kind: AppButtonKind.quiet,
                                compact: true,
                                onPressed: _resetSimulation,
                              ),
                            ),
                          )
                        : null;
                    if (wide) {
                      return ListView(
                        padding: padding,
                        children: [
                          ?resetRow,
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                flex: 5,
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    overviewCard,
                                    const SizedBox(height: 16),
                                      addFormCard,
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 24),
                                Expanded(flex: 7, child: rightContent),
                              ],
                            ),
                          ],
                        );
                      }
                      return ListView(
                        padding: padding,
                        children: [
                          ?resetRow,
                          overviewCard,
                          const SizedBox(height: 16),
                          addFormCard,
                          const SizedBox(height: 20),
                          rightContent,
                        ],
                      );
                    },
                  ),
                );
              },
            );
    if (widget.embedded) return body;
    return SubpageScaffold(
      title: 'GPA 模拟试算',
      actions: [
        if (auth.isSignedIn && data?.hasValue == true)
          AppButton(
            key: const ValueKey('sim-reset-button'),
            label: '重置',
            kind: AppButtonKind.quiet,
            compact: true,
            onPressed: _simulation.hasChanges ? _resetSimulation : null,
          ),
      ],
      body: body,
    );
  }

  Widget _buildOverviewCard(
    BuildContext context,
    GpaSimulationResult result, {
    required bool graduate,
  }) {
    final p = AppPalette.of(context);
    final delta = result.delta;
    final hasUp = delta != null && delta > 0.0005;
    final hasDown = delta != null && delta < -0.0005;
    final deltaTone = hasUp
        ? AppStatusTone.success
        : hasDown
        ? AppStatusTone.danger
        : AppStatusTone.neutral;
    final deltaLabel = delta == null
        ? '待输入'
        : hasUp
        ? '+${delta.toStringAsFixed(2)}'
        : hasDown
        ? delta.toStringAsFixed(2)
        : '0.00';
    final simulatedColor = hasUp
        ? p.success
        : hasDown
        ? p.danger
        : result.simulatedGpa == null
        ? p.muted
        : p.ink;
    final touch = AppMobileUi.useTouchChrome(context);

    return AppGlassSurface(
      key: const ValueKey('sim-overview-card'),
      hero: true,
      blur: 0,
      opacity: 1,
      padding: EdgeInsets.all(touch ? 18 : 22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '真实与模拟对比',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: p.ink,
                  ),
                ),
              ),
              AppStatusBadge(
                deltaLabel,
                key: const ValueKey('sim-delta-badge'),
                tone: deltaTone,
                pill: true,
              ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '真实 GPA',
                      style: TextStyle(fontSize: 12, color: p.muted),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      result.actualGpa?.toStringAsFixed(2) ?? '—',
                      key: const ValueKey('sim-actual-gpa'),
                      style: TextStyle(
                        fontSize: touch ? 32 : 38,
                        height: 1.15,
                        fontWeight: FontWeight.w600,
                        color: result.actualGpa == null ? p.muted : p.ink,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '模拟 GPA',
                      style: TextStyle(fontSize: 12, color: p.muted),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      result.simulatedGpa?.toStringAsFixed(2) ?? '—',
                      key: const ValueKey('sim-simulated-gpa'),
                      style: TextStyle(
                        fontSize: touch ? 32 : 38,
                        height: 1.15,
                        fontWeight: FontWeight.w600,
                        color: simulatedColor,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Divider(height: 1, color: p.heroRim),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: AppMetric(
                  label: '真实学分',
                  valueSize: 22,
                  inset: true,
                  value: result.actualCredits.toStringAsFixed(1),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: AppMetric(
                  label: '模拟学分',
                  valueSize: 22,
                  inset: true,
                  value: result.simulatedCredits.toStringAsFixed(1),
                ),
              ),
            ],
          ),
          if (_simulation.hasChanges || graduate || _excludeGeneral) ...[
            const SizedBox(height: 12),
            Wrap(
              spacing: 12,
              runSpacing: 4,
              children: [
                if (_simulation.addedCourses.isNotEmpty)
                  Text(
                    '新增 ${_simulation.addedCourses.length} 门',
                    style: TextStyle(fontSize: 12, color: p.primary),
                  ),
                if (_simulation.overrides.isNotEmpty)
                  Text(
                    '改分 ${_simulation.overrides.length} 门',
                    style: TextStyle(fontSize: 12, color: p.primary),
                  ),
                if (graduate)
                  Text(
                    '研究生模式按直接绩点试算',
                    style: TextStyle(fontSize: 12, color: p.muted),
                  ),
                if (_excludeGeneral)
                  Text(
                    '已排除通识课程',
                    style: TextStyle(fontSize: 12, color: p.muted),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildAddCourseCard(BuildContext context, {required bool graduate}) {
    final p = AppPalette.of(context);
    final effectiveMode = graduate
        ? SimulatedScoreInputMode.points
        : _inputMode;
    final previewPoints = switch (effectiveMode) {
      SimulatedScoreInputMode.score =>
        double.tryParse(_scoreController.text.trim()) != null
            ? xmuUndergraduatePointsForScore(
                double.parse(_scoreController.text.trim()),
              )
            : null,
      SimulatedScoreInputMode.grade => xmuUndergraduatePointsForLetter(
        _selectedLetter,
      ),
      SimulatedScoreInputMode.points => double.tryParse(
        _pointsController.text.trim(),
      ),
    };

    return Panel(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '添加预计课程',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w600,
              color: p.ink,
            ),
          ),
          const SizedBox(height: 12),
          if (!graduate) ...[
            AppSegmentedControl<SimulatedScoreInputMode>(
              key: const ValueKey('sim-input-mode'),
              expanded: true,
              compact: true,
              value: _inputMode,
              segments: const [
                AppSegment(value: SimulatedScoreInputMode.score, label: '百分制'),
                AppSegment(value: SimulatedScoreInputMode.grade, label: '等级'),
                AppSegment(value: SimulatedScoreInputMode.points, label: '绩点'),
              ],
              onChanged: (mode) => setState(() {
                _inputMode = mode;
                _formError = null;
              }),
            ),
            const SizedBox(height: 12),
          ],
          TextField(
            key: const ValueKey('sim-add-title'),
            controller: _titleController,
            textInputAction: TextInputAction.next,
            decoration: const InputDecoration(
              labelText: '课程名称（选填）',
              hintText: '例如 操作系统',
            ),
          ),
          const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 108,
                child: TextField(
                  key: const ValueKey('sim-add-credits'),
                  controller: _creditsController,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(
                    labelText: '学分',
                    hintText: '2.0',
                  ),
                  onChanged: (_) => setState(() => _formError = null),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: switch (effectiveMode) {
                  SimulatedScoreInputMode.score => TextField(
                    key: const ValueKey('sim-add-score'),
                    controller: _scoreController,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    textInputAction: TextInputAction.done,
                    decoration: const InputDecoration(
                      labelText: '预计分数',
                      hintText: '0 到 100',
                    ),
                    onChanged: (_) => setState(() => _formError = null),
                    onSubmitted: (_) => _addCourse(graduate: graduate),
                  ),
                  SimulatedScoreInputMode.grade => AppShellSelect<String>(
                    key: const ValueKey('sim-add-grade'),
                    plain: true,
                    compact: false,
                    semanticLabel: '选择预计等级',
                    value: _selectedLetter,
                    items: xmuLetterGrades,
                    labelOf: (item) =>
                        '$item  绩点 ${xmuUndergraduatePointsForLetter(item)?.toStringAsFixed(1) ?? '—'}',
                    onChanged: (next) => setState(() {
                      _selectedLetter = next;
                      _formError = null;
                    }),
                  ),
                  SimulatedScoreInputMode.points => TextField(
                    key: const ValueKey('sim-add-points'),
                    controller: _pointsController,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    textInputAction: TextInputAction.done,
                    decoration: const InputDecoration(
                      labelText: '预计绩点',
                      hintText: '如 3.7',
                    ),
                    onChanged: (_) => setState(() => _formError = null),
                    onSubmitted: (_) => _addCourse(graduate: graduate),
                  ),
                },
              ),
            ],
          ),
          if (previewPoints != null) ...[
            const SizedBox(height: 8),
            Text(
              '对应绩点 ${previewPoints.toStringAsFixed(2)}',
              style: TextStyle(fontSize: 12, color: p.muted),
            ),
          ],
          if (_formError != null) ...[
            const SizedBox(height: 8),
            Text(
              _formError!,
              style: TextStyle(fontSize: 12, color: p.danger),
            ),
          ],
          const SizedBox(height: 14),
          Align(
            alignment: Alignment.centerRight,
            child: AppButton(
              key: const ValueKey('sim-add-submit'),
              label: '加入模拟',
              icon: AppIcons.add,
              compact: true,
              onPressed: () => _addCourse(graduate: graduate),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCoursesColumn(
    BuildContext context, {
    required List<GradeRecord> eligibleRecords,
    required bool graduate,
  }) {
    final p = AppPalette.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_simulation.addedCourses.isNotEmpty) ...[
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 4,
            children: [
              Text(
                '新增预计课程',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                  color: p.ink,
                ),
              ),
              Text(
                '已添加 ${_simulation.addedCourses.length} 门',
                style: TextStyle(fontSize: 12, color: p.muted),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Panel(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                for (final (index, course)
                    in _simulation.addedCourses.indexed) ...[
                  if (index > 0)
                    Divider(
                      height: 1,
                      indent: 16,
                      endIndent: 16,
                      color: p.border,
                    ),
                  _AddedCourseRow(
                    key: ValueKey('sim-added-course-${course.id}'),
                    course: course,
                    graduate: graduate,
                    onEdit: () => _editAddedCourse(course, graduate: graduate),
                    onDelete: () => setState(
                      () => _simulation = _simulation.withoutAddedCourse(
                        course.id,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 20),
        ],
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 12,
          runSpacing: 4,
          children: [
            Text(
              '已有课程重修模拟',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w600,
                color: p.ink,
              ),
            ),
            Wrap(
              spacing: 12,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  '可模拟 ${eligibleRecords.length} 门',
                  style: TextStyle(fontSize: 12, color: p.muted),
                ),
                if (_simulation.hasChanges)
                  AppTextLink('一键重置', onPressed: _resetSimulation),
              ],
            ),
          ],
        ),
        const SizedBox(height: 10),
        if (eligibleRecords.isEmpty)
          const Panel(
            padding: EdgeInsets.symmetric(horizontal: 20, vertical: 28),
            child: EmptyHint(
              icon: AppIcons.document,
              title: '暂无可模拟的已有课程',
              detail: '可先添加预计课程进行试算',
            ),
          )
        else
          Panel(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                for (final (index, record) in eligibleRecords.indexed) ...[
                  if (index > 0)
                    Divider(
                      height: 1,
                      indent: 16,
                      endIndent: 16,
                      color: p.border,
                    ),
                  _ExistingCourseRow(
                    key: ValueKey('sim-existing-course-${record.id}'),
                    record: record,
                    courseOverride: _simulation.overrides[record.id],
                    graduate: graduate,
                    onEdit: () =>
                        _editExistingCourse(record, graduate: graduate),
                    onReset: _simulation.overrides.containsKey(record.id)
                        ? () => setState(
                            () => _simulation = _simulation.withoutOverride(
                              record.id,
                            ),
                          )
                        : null,
                  ),
                ],
              ],
            ),
          ),
      ],
    );
  }
}

class _AddedCourseRow extends StatelessWidget {
  const _AddedCourseRow({
    super.key,
    required this.course,
    required this.graduate,
    required this.onEdit,
    required this.onDelete,
  });

  final SimulatedCourse course;
  final bool graduate;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final points = course.resolvedPoints(graduate: graduate);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 10, 12),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AppTruncatedText(
                  course.title,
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
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      '${_formatCredits(course.credits)} 学分',
                      style: TextStyle(fontSize: 12, color: p.muted),
                    ),
                    Text(
                      '预计 ${course.displayScore(graduate: graduate)}',
                      style: TextStyle(fontSize: 12, color: p.primary),
                    ),
                    if (points != null)
                      Text(
                        '绩点 ${points.toStringAsFixed(2)}',
                        style: TextStyle(fontSize: 12, color: p.muted),
                      ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          AppButton(
            key: ValueKey('sim-added-edit-${course.id}'),
            label: '改分',
            kind: AppButtonKind.secondary,
            inline: true,
            onPressed: onEdit,
          ),
          const SizedBox(width: 4),
          AppIconButton(
            key: ValueKey('sim-added-delete-${course.id}'),
            tooltip: '删除预计课程',
            icon: const Icon(AppIcons.remove, size: 16),
            onPressed: onDelete,
          ),
        ],
      ),
    );
  }
}

class _ExistingCourseRow extends StatelessWidget {
  const _ExistingCourseRow({
    super.key,
    required this.record,
    required this.courseOverride,
    required this.graduate,
    required this.onEdit,
    required this.onReset,
  });

  final GradeRecord record;
  final SimulatedCourseOverride? courseOverride;
  final bool graduate;
  final VoidCallback onEdit;
  final VoidCallback? onReset;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final modified = courseOverride != null;
    final simulatedPoints = courseOverride?.resolvedPoints(graduate: graduate);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: AppTruncatedText(
                        record.title,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w500,
                          color: p.ink,
                        ),
                      ),
                    ),
                    if (modified) ...[
                      const SizedBox(width: 8),
                      const AppStatusBadge(
                        '已改分',
                        tone: AppStatusTone.accent,
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 10,
                  runSpacing: 4,
                  children: [
                    Text(
                      '${_formatCredits(record.credits)} 学分',
                      style: TextStyle(fontSize: 12, color: p.muted),
                    ),
                    Text(
                      '原成绩 ${record.score}',
                      style: TextStyle(fontSize: 12, color: p.muted),
                    ),
                    Text(
                      '原绩点 ${record.points?.toStringAsFixed(2) ?? '—'}',
                      style: TextStyle(fontSize: 12, color: p.muted),
                    ),
                    if (modified)
                      Text(
                        '模拟 ${courseOverride!.displayScore(graduate: graduate)} (${simulatedPoints?.toStringAsFixed(2) ?? '—'})',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: p.primary,
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          if (onReset != null) ...[
            AppIconButton(
              key: ValueKey('sim-existing-reset-${record.id}'),
              tooltip: '恢复原成绩',
              icon: const Icon(AppIcons.refresh, size: 15),
              onPressed: onReset,
            ),
            const SizedBox(width: 4),
          ],
          AppButton(
            key: ValueKey('sim-existing-edit-${record.id}'),
            label: modified ? '修改' : '重修模拟',
            kind: AppButtonKind.secondary,
            inline: true,
            onPressed: onEdit,
          ),
        ],
      ),
    );
  }
}

String _formatCredits(double value) => value == value.roundToDouble()
    ? value.toInt().toString()
    : value.toStringAsFixed(1);

String _formatScoreValue(double value) => value == value.roundToDouble()
    ? value.toInt().toString()
    : value.toStringAsFixed(1);
