import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:xmu_rollcall/app/chrome.dart';
import 'package:xmu_rollcall/core/theme/app_tokens.dart';
import 'package:xmu_rollcall/features/auth/auth_controller.dart';
import 'package:xmu_rollcall/features/rollcall/rollcall_account.dart';
import 'package:xmu_rollcall/features/schedule/semester_preferences.dart';
import 'exam_models.dart';
import 'exam_providers.dart';

class ExamPage extends ConsumerStatefulWidget {
  const ExamPage({super.key, this.embedded = false});
  final bool embedded;
  @override
  ConsumerState<ExamPage> createState() => _ExamPageState();
}

class _ExamPageState extends ConsumerState<ExamPage>
    with WidgetsBindingObserver {
  Timer? _clock;
  ExamStatus? _status;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // Presentation only: an examination finishing does not need a request.
    _clock = Timer.periodic(const Duration(minutes: 1), (_) {
      if (mounted &&
          TickerMode.valuesOf(context).enabled &&
          ModalRoute.of(context)?.isCurrent == true &&
          WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
        setState(() {});
      }
    });
  }

  @override
  void dispose() {
    _clock?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed &&
        TickerMode.valuesOf(context).enabled &&
        ModalRoute.of(context)?.isCurrent == true &&
        ref.read(authControllerProvider).isSignedIn) {
      ref.invalidate(examSnapshotProvider);
      setState(() {});
    }
  }

  Future<void> _refresh() async {
    try {
      await ref.read(examSnapshotProvider.notifier).refresh();
    } catch (_) {
      /* provider presents error */
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = ref.watch(authControllerProvider);
    final selected = ref.watch(selectedRollcallAccountProvider);
    final data = auth.isSignedIn ? ref.watch(examSnapshotProvider) : null;
    final updating =
        auth.isSignedIn &&
        (data!.isLoading || ref.read(examSnapshotProvider.notifier).updating);
    final now = ref.read(examClockProvider)();
    final refreshAction = auth.isSignedIn
        ? AppRefreshButton(
            key: ValueKey('exams-refresh-${auth.profile?.id}-$selected'),
            tooltip: '更新考试安排',
            busy: updating,
            onRefresh: _refresh,
          )
        : null;
    final body = !auth.isSignedIn
        ? const EmptyHint(
            icon: AppIcons.person,
            title: '请先登录',
            detail: '查看当前账号的本科考试安排',
          )
        : data!.when(
            skipLoadingOnReload: data.hasValue,
            skipLoadingOnRefresh: data.hasValue,
            loading: () => const Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CircularProgressIndicator(),
                  SizedBox(height: 16),
                  Text('正在读取考试安排…'),
                ],
              ),
            ),
              error: (error, _) => EmptyHint(
                icon: AppIcons.calendar,
                title: '暂时无法读取考试安排',
                detail: error is FormatException
                    ? error.message
                    : '请稍后重试，或重新登录当前账号以连接教务',
                action: FilledButton(
                  onPressed: _refresh,
                  child: const Text('重试'),
                ),
              ),
              data: (snapshot) {
                if (snapshot.term != currentSemester(now)) {
                  return EmptyHint(
                    icon: AppIcons.calendar,
                    title: '已进入新学期',
                    action: FilledButton(
                      onPressed: _refresh,
                      child: const Text('读取本学期'),
                    ),
                  );
                }
                final notifier = ref.read(examSnapshotProvider.notifier);
                final groups = <ExamStatus, List<AcademicExam>>{
                  for (final status in ExamStatus.values)
                    status:
                        snapshot.exams
                            .where((e) => e.statusAt(now) == status)
                            .toList()
                          ..sort(
                            (a, b) => (a.start ?? a.date ?? now).compareTo(
                              b.start ?? b.date ?? now,
                            ),
                          ),
                };
                return AppPageViewport(
                  maxWidth: AppLayout.workspaceMaxWidth,
                  builder: (context, contentInsets) => ListView(
                    padding:
                        contentInsets +
                        EdgeInsets.fromLTRB(
                          AppSpace.pageXOf(context),
                          widget.embedded
                              ? AppSpace.md
                              : (AppMobileUi.useTouchChrome(context)
                                    ? 16.0
                                    : 12.0),
                          AppSpace.pageXOf(context),
                          28,
                        ),
                    children: [
                      _ExamOverview(
                        snapshot: snapshot,
                        groups: groups,
                        now: now,
                        updating: notifier.updating,
                        warning: notifier.warning,
                        status: _status,
                        onStatusChanged: (value) =>
                            setState(() => _status = value),
                      ),
                      if (_status != null &&
                          snapshot.exams.isNotEmpty &&
                          groups[_status]!.isEmpty) ...[
                        const SizedBox(height: 16),
                        Panel(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 24,
                            vertical: 36,
                          ),
                          child: Center(
                            child: Text(
                              '该状态暂无考试安排',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: AppPalette.of(context).muted,
                                fontSize: 13,
                              ),
                            ),
                          ),
                        ),
                      ],
                      if (snapshot.exams.isEmpty)
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 40),
                          child: EmptyHint(
                            icon: AppIcons.calendar,
                            title: '本学期暂无考试安排',
                          ),
                        ),
                      for (final status in [
                        ExamStatus.upcoming,
                        ExamStatus.unarranged,
                        ExamStatus.finished,
                      ])
                        if (groups[status]!.isNotEmpty &&
                            (_status == null || _status == status)) ...[
                          Padding(
                            padding: const EdgeInsets.only(top: 16, bottom: 8),
                            child: Row(
                              children: [
                                Text(
                                  _label(status),
                                  style: TextStyle(
                                    color: AppPalette.of(context).ink,
                                    fontWeight: FontWeight.w600,
                                    fontSize: 17,
                                  ),
                                ),
                                const SizedBox(width: 10),
                                AppStatusBadge('${groups[status]!.length}'),
                                if (status == ExamStatus.finished) ...[
                                  const SizedBox(width: 12),
                                  Flexible(
                                    child: Text(
                                      '按公布的结束时间归类',
                                      style: TextStyle(
                                        color: AppPalette.of(context).muted,
                                        fontSize: 12,
                                      ),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                          Panel(
                            padding: EdgeInsets.zero,
                            child: Column(
                              children: [
                                for (final (index, exam)
                                    in groups[status]!.indexed) ...[
                                  if (index > 0)
                                    Divider(
                                      height: 1,
                                      indent: 20,
                                      endIndent: 20,
                                      color: AppPalette.of(context).border,
                                    ),
                                  _ExamCard(
                                    exam: exam,
                                    now: now,
                                    featured:
                                        status == ExamStatus.upcoming &&
                                        index == 0,
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ],
                    ],
                  ),
                );
              },
            );
    if (widget.embedded) {
      return body;
    }
    return SubpageScaffold(
      title: '考试安排',
      actions: [?refreshAction],
      body: body,
    );
  }
}

String _label(ExamStatus status) => switch (status) {
  ExamStatus.unarranged => '未安排',
  ExamStatus.upcoming => '未考试',
  ExamStatus.finished => '已考试',
};
String _time(DateTime time) =>
    '${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}';

class _ExamOverview extends StatelessWidget {
  const _ExamOverview({
    required this.snapshot,
    required this.groups,
    required this.now,
    required this.updating,
    required this.warning,
    required this.status,
    required this.onStatusChanged,
  });
  final ExamStatus? status;
  final ValueChanged<ExamStatus?> onStatusChanged;
  final ExamSnapshot snapshot;
  final Map<ExamStatus, List<AcademicExam>> groups;
  final DateTime now;
  final bool updating;
  final String? warning;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final touch = AppMobileUi.useTouchChrome(context);
    final upcoming = groups[ExamStatus.upcoming]!;
    final finished = groups[ExamStatus.finished]!;
    final unarranged = groups[ExamStatus.unarranged]!;
    final total = snapshot.exams.length;
    final doneCount = finished.length;
    final progress = total > 0 ? doneCount / total : 0.0;
    final nextExam = upcoming.firstOrNull;
    final nextTag = nextExam?.date != null
        ? formatRelativeDayTag(nextExam!.date!, now)
        : null;
    final cleanSummary = upcoming.isNotEmpty
        ? (nextTag != null
              ? '待考 ${upcoming.length} 场，最近一场 $nextTag'
              : '待考 ${upcoming.length} 场')
        : unarranged.isNotEmpty
        ? '尚有 ${unarranged.length} 门待公布时间'
        : total > 0
        ? '本学期考试已全部结束'
        : '本学期暂无考试安排';

    return AppGlassSurface(
      hero: true,
      blur: 0,
      opacity: 1,
      padding: EdgeInsets.symmetric(
        horizontal: touch ? AppSpace.md : 18,
        vertical: 10,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            key: const ValueKey('exam-metadata'),
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: AppSpace.xs,
                      runSpacing: AppSpace.xxs,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          '${snapshot.term.substring(0, 4)}—${int.parse(snapshot.term.substring(0, 4)) + 1}学年',
                          style: AppTypography.body.copyWith(
                            color: p.ink,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        AppStatusBadge('第${snapshot.term[4]}学期'),
                        if (MediaQuery.textScalerOf(context).scale(1) <= 1.3)
                          Text(
                            cleanSummary,
                            style: AppTypography.caption.copyWith(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: upcoming.isNotEmpty && nextTag == '今天'
                                  ? p.primary
                                  : p.inkBody,
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '上次核对 ${snapshot.at.toLocal().toString().substring(0, 16)}',
                      style: AppTypography.caption.copyWith(color: p.muted),
                    ),
                  ],
                ),
              ),
              if (total > 0 && MediaQuery.textScalerOf(context).scale(1) <= 1.8) ...[
                const SizedBox(width: AppSpace.md),
                AppRingChart(
                  progress: progress,
                  size: 46,
                  strokeWidth: 4.5,
                  color: doneCount == total ? p.success : p.dataAccent,
                  semanticsLabel: '考试完成进度',
                  center: Text(
                    '$doneCount/$total',
                    style: AppTypography.caption.copyWith(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: p.ink,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 6),
          LayoutBuilder(
            builder: (context, bounds) => SizedBox(
              width: bounds.maxWidth.clamp(0.0, 500.0),
              child: AppSegmentedControl<ExamStatus?>(
                key: const ValueKey('exam-status-filter'),
                value: status,
                onChanged: onStatusChanged,
                expanded: true,
                compact: true,
                trackOnTouch: true,
                segments: [
                  AppSegment<ExamStatus?>(
                    value: null,
                    label: '全部 ${snapshot.exams.length}',
                  ),
                  for (final item in [
                    ExamStatus.upcoming,
                    ExamStatus.unarranged,
                    ExamStatus.finished,
                  ])
                    AppSegment<ExamStatus?>(
                      value: item,
                      label:
                          '${_label(item)} ${groups[item]!.length}${item == ExamStatus.unarranged ? '门' : '场'}',
                    ),
                ],
              ),
            ),
          ),
          if (updating) ...[
            const SizedBox(height: 12),
            const LinearProgressIndicator(minHeight: 2),
            const SizedBox(height: 8),
            Text('正在核对教务更新…', style: TextStyle(color: p.muted, fontSize: 12)),
          ],
          if (warning != null) ...[
            const SizedBox(height: 12),
            Text(
              '$warning；已有安排仍保留',
              style: TextStyle(color: p.warning, fontSize: 12),
            ),
          ],
        ],
      ),
    );
  }
}

class _ExamCard extends StatelessWidget {
  const _ExamCard({
    required this.exam,
    required this.now,
    this.featured = false,
  });
  final AcademicExam exam;
  final DateTime now;
  final bool featured;
  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final date = exam.date;
    final status = exam.statusAt(now);
    final finished = status == ExamStatus.finished;
    final touch = AppMobileUi.useTouchChrome(context);
    final timing = date == null
        ? '考试时间尚未公布'
        : exam.start == null || exam.end == null
        ? '时间待公布'
        : '${_time(exam.start!)}—${_time(exam.end!)}';
    final dayTag = date != null && status == ExamStatus.upcoming
        ? formatRelativeDayTag(date, now)
        : null;
    final color = finished ? p.muted : p.ink;
    final time = Text(
      timing,
      style: TextStyle(
        color: featured ? p.primary : color,
        fontSize: touch ? 14.5 : 15.5,
        height: 1.4,
        fontWeight: FontWeight.w600,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    );
    final title = AppTruncatedText(
      exam.course,
      style: TextStyle(
        color: color,
        fontSize: 16,
        fontWeight: FontWeight.w600,
        height: 1.4,
      ),
    );
    final details = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (touch) ...[
          title,
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              time,
              if (dayTag != null)
                AppStatusBadge(
                  dayTag,
                  tone: (dayTag == '今天' || dayTag == '明天')
                      ? AppStatusTone.accent
                      : AppStatusTone.neutral,
                ),
            ],
          ),
        ] else
          Row(
            children: [
              Expanded(child: title),
              if (dayTag != null) ...[
                const SizedBox(width: 10),
                AppStatusBadge(
                  dayTag,
                  tone: (dayTag == '今天' || dayTag == '明天')
                      ? AppStatusTone.accent
                      : AppStatusTone.neutral,
                ),
              ],
              const SizedBox(width: 16),
              time,
            ],
          ),
        if (date != null ||
            exam.seat.isNotEmpty ||
            exam.mode.isNotEmpty ||
            exam.name.isNotEmpty) ...[
          const SizedBox(height: 8),
          Wrap(
            spacing: 14,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (date != null)
                Text(
                  exam.room.isEmpty ? '地点待公布' : exam.room,
                  style: TextStyle(
                    color: finished ? p.muted : p.inkBody,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w500,
                    height: 1.4,
                  ),
                ),
              if (exam.seat.isNotEmpty)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: finished ? p.pillMuted : p.subWell,
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(
                      color: finished ? p.border : p.subWellRim,
                    ),
                  ),
                  child: Text(
                    '座位 ${exam.seat}',
                    style: TextStyle(
                      color: finished ? p.muted : p.ink,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              if (exam.mode.isNotEmpty)
                Text(
                  exam.mode,
                  style: TextStyle(color: p.subtle, fontSize: 12),
                ),
              if (exam.name.isNotEmpty)
                Text(
                  exam.name,
                  style: TextStyle(color: p.subtle, fontSize: 12),
                ),
            ],
          ),
        ],
      ],
    );
    return Padding(
      key: ValueKey('exam-${exam.id}'),
      padding: EdgeInsets.all(touch ? (MediaQuery.textScalerOf(context).scale(1) > 1.8 ? 12 : 16) : 20),
      child: LayoutBuilder(
        builder: (context, bounds) {
          final scaler = MediaQuery.textScalerOf(context);
          if (bounds.maxWidth < 380 && scaler.scale(14) > 18) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  date == null
                      ? '待安排'
                      : '${date.month}月${date.day}日  周${'一二三四五六日'[date.weekday - 1]}',
                  style: TextStyle(
                    color: featured ? p.primary : p.muted,
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const SizedBox(height: 12),
                details,
              ],
            );
          }
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 68 * scaler.scale(1),
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                decoration: BoxDecoration(
                  color: featured
                      ? p.accentSurface
                      : (finished ? Colors.transparent : p.subWell),
                  borderRadius: BorderRadius.circular(AppRadii.subWell),
                  border: featured
                      ? Border.all(color: p.accentRim)
                      : (finished ? null : Border.all(color: p.subWellRim)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Text(
                      date == null
                          ? '待定'
                          : '${date.month.toString().padLeft(2, '0')}/${date.day.toString().padLeft(2, '0')}',
                      style: TextStyle(
                        color: featured ? p.primary : color,
                        fontSize: date == null ? 14 : 18,
                        fontWeight: FontWeight.w600,
                        height: 1.25,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    if (date != null) ...[
                      const SizedBox(height: 3),
                      Text(
                        '周${'一二三四五六日'[date.weekday - 1]}',
                        style: TextStyle(
                          color: featured ? p.primary : p.muted,
                          fontSize: 11.5,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 16),
              Expanded(child: details),
            ],
          );
        },
      ),
    );
  }
}
