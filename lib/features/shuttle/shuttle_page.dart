import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:xmu_rollcall/app/chrome.dart';
import 'package:xmu_rollcall/core/theme/app_tokens.dart';
import 'package:xmu_rollcall/features/browser/campus_website.dart';

import 'shuttle_models.dart';
import 'shuttle_providers.dart';
import 'shuttle_schedule_data.dart';

/// Cross-campus shuttle timetable, next departure countdown, and stop guide.
class ShuttlePage extends ConsumerStatefulWidget {
  const ShuttlePage({super.key, this.embedded = false});
  final bool embedded;

  @override
  ConsumerState<ShuttlePage> createState() => _ShuttlePageState();
}

class _ShuttlePageState extends ConsumerState<ShuttlePage> {
  Timer? _tickTimer;

  @override
  void initState() {
    super.initState();
    _tickTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _tickTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final direction = ref.watch(shuttleDirectionProvider);
    final dayType = ref.watch(shuttleDayTypeProvider);
    final now = ref.watch(shuttleClockProvider)();
    final routes = shuttleRoutesForDirection(direction);
    final soonest = computeSoonestShuttle(routes, now, dayType);
    final pageX = AppSpace.pageXOf(context);
    final stackGap = AppSpace.stackOf(context);

    final body = AppPageViewport(
      maxWidth: AppLayout.workspaceMaxWidth,
      builder: (context, contentInsets) => LayoutBuilder(
        builder: (context, constraints) {
          final contentWidth =
              constraints.maxWidth - contentInsets.horizontal - pageX * 2;
          final wideDesktop = contentWidth >= 840;
          final compactWidth = contentWidth < 600;

          return ListView(
            padding:
                contentInsets +
                EdgeInsets.fromLTRB(pageX, AppSpace.md, pageX, AppSpace.xl),
            children: [
              _FilterBar(
                direction: direction,
                dayType: dayType,
                compact: compactWidth,
                onDirectionChanged: (value) => ref
                    .read(shuttleDirectionProvider.notifier)
                    .setDirection(value),
                onDayTypeChanged: (value) =>
                    ref.read(shuttleDayTypeProvider.notifier).state = value,
              ),
              SizedBox(height: stackGap),
              if (soonest != null) ...[
                _NextShuttleHeroCard(
                  direction: direction,
                  dayType: dayType,
                  route: soonest.route,
                  result: soonest.result,
                  compact: compactWidth,
                ),
                SizedBox(height: stackGap),
              ],
              _RouteScheduleGrid(
                routes: routes,
                now: now,
                dayType: dayType,
                twoColumns: wideDesktop,
              ),
              SizedBox(height: stackGap),
              _OfficialAndRulesSection(
                compact: compactWidth,
                onOpenOfficial: () => openCampusWebsite(
                  context,
                  title: '翔安校区班车信息',
                  url: shuttleOfficialInfoUrl,
                ),
              ),
            ],
          );
        },
      ),
    );

    if (widget.embedded) return body;

    return SubpageScaffold(
      title: '跨校区班车',
      body: body,
    );
  }
}

class _FilterBar extends StatelessWidget {
  const _FilterBar({
    required this.direction,
    required this.dayType,
    required this.compact,
    required this.onDirectionChanged,
    required this.onDayTypeChanged,
  });

  final ShuttleDirection direction;
  final ShuttleDayType dayType;
  final bool compact;
  final ValueChanged<ShuttleDirection> onDirectionChanged;
  final ValueChanged<ShuttleDayType> onDayTypeChanged;

  @override
  Widget build(BuildContext context) {
    final directionControl = AppSegmentedControl<ShuttleDirection>(
      expanded: compact,
      trackOnTouch: true,
      value: direction,
      onChanged: onDirectionChanged,
      segments: const [
        AppSegment(
          value: ShuttleDirection.simingToXiangan,
          label: '思明去翔安',
        ),
        AppSegment(
          value: ShuttleDirection.xianganToSiming,
          label: '翔安回思明',
        ),
      ],
    );

    final dayTypeControl = AppSegmentedControl<ShuttleDayType>(
      expanded: compact,
      trackOnTouch: true,
      value: dayType,
      onChanged: onDayTypeChanged,
      segments: const [
        AppSegment(value: ShuttleDayType.weekday, label: '工作日'),
        AppSegment(value: ShuttleDayType.weekend, label: '双休及节假日'),
      ],
    );

    if (compact) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          directionControl,
          const SizedBox(height: AppSpace.sm),
          dayTypeControl,
        ],
      );
    }

    return Wrap(
      spacing: AppSpace.sm,
      runSpacing: AppSpace.sm,
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [directionControl, dayTypeControl],
    );
  }
}

class _NextShuttleHeroCard extends StatelessWidget {
  const _NextShuttleHeroCard({
    required this.direction,
    required this.dayType,
    required this.route,
    required this.result,
    required this.compact,
  });

  final ShuttleDirection direction;
  final ShuttleDayType dayType;
  final ShuttleRoute route;
  final NextShuttleResult result;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final ended = result.endedToday;
    final nextTimeText = result.nextTime ?? '--:--';
    final countdownText = ended
        ? '今日已收班'
        : formatShuttleCountdown(result.remainingMinutes ?? 0);

    final nextTimeMetric = AppMetric(
      label: ended ? '明日首班' : '最近一班发车',
      value: nextTimeText,
      valueSize: compact ? 24 : 28,
      valueColor: ended ? p.ink : p.primary,
      inset: true,
    );

    final countdownMetric = AppMetric(
      label: ended ? '今日班次状态' : '距离发车',
      value: countdownText,
      valueSize: compact ? 20 : 24,
      valueColor: ended ? p.muted : p.ink,
      inset: true,
    );

    final routeMetric = AppMetric(
      label: ended ? '明日首班线路' : '最近发车线路',
      value: route.name,
      valueSize: compact ? 18 : 22,
      valueColor: p.ink,
      inset: true,
    );

    return AppGlassSurface(
      hero: true,
      padding: EdgeInsets.all(compact ? AppSpace.md : AppSpace.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: AppSpace.xs,
            runSpacing: AppSpace.xs,
            crossAxisAlignment: WrapCrossAlignment.center,
            alignment: WrapAlignment.spaceBetween,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(AppIcons.clock, size: 16, color: p.primary),
                  const SizedBox(width: 6),
                  Text(
                    direction.label,
                    style: AppTypography.sectionTitle.copyWith(color: p.ink),
                  ),
                ],
              ),
              AppStatusBadge(
                ended ? '今日已收班' : '${dayType.label}运行中',
                tone: ended ? AppStatusTone.neutral : AppStatusTone.accent,
              ),
            ],
          ),
          const SizedBox(height: AppSpace.md),
          if (compact) ...[
            Row(
              children: [
                Expanded(child: nextTimeMetric),
                const SizedBox(width: AppSpace.sm),
                Expanded(child: countdownMetric),
              ],
            ),
            const SizedBox(height: AppSpace.sm),
            routeMetric,
          ] else
            Row(
              children: [
                Expanded(child: nextTimeMetric),
                const SizedBox(width: AppSpace.sm),
                Expanded(child: countdownMetric),
                const SizedBox(width: AppSpace.sm),
                Expanded(child: routeMetric),
              ],
            ),
          const SizedBox(height: AppSpace.sm),
          Text(
            ended
                ? '今日班次已全部发完，明日首班 ${route.name} $nextTimeText 自${route.stops.first}始发。'
                : '始发站 ${route.stops.first} 发往 ${route.stops.last}，请按途经站序提前候车。',
            style: AppTypography.caption.copyWith(color: p.muted),
          ),
          const SizedBox(height: 4),
          Text(
            shuttleScheduleNotice,
            style: AppTypography.caption.copyWith(color: p.subtle),
          ),
        ],
      ),
    );
  }
}

class _RouteScheduleGrid extends StatelessWidget {
  const _RouteScheduleGrid({
    required this.routes,
    required this.now,
    required this.dayType,
    required this.twoColumns,
  });

  final List<ShuttleRoute> routes;
  final DateTime now;
  final ShuttleDayType dayType;
  final bool twoColumns;

  @override
  Widget build(BuildContext context) {
    if (!twoColumns || routes.length < 2) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < routes.length; i++) ...[
            if (i > 0) const SizedBox(height: AppSpace.md),
            _RouteCard(
              route: routes[i],
              result: computeNextShuttle(routes[i], now, dayType),
              dayType: dayType,
            ),
          ],
        ],
      );
    }

    final rows = <Widget>[];
    for (var i = 0; i < routes.length; i += 2) {
      if (i > 0) rows.add(const SizedBox(height: AppSpace.md));
      final first = routes[i];
      final second = i + 1 < routes.length ? routes[i + 1] : null;
      rows.add(
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: _RouteCard(
                route: first,
                result: computeNextShuttle(first, now, dayType),
                dayType: dayType,
              ),
            ),
            const SizedBox(width: AppSpace.md),
            Expanded(
              child: second != null
                  ? _RouteCard(
                      route: second,
                      result: computeNextShuttle(second, now, dayType),
                      dayType: dayType,
                    )
                  : const SizedBox.shrink(),
            ),
          ],
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: rows,
    );
  }
}

class _RouteCard extends StatelessWidget {
  const _RouteCard({
    required this.route,
    required this.result,
    required this.dayType,
  });

  final ShuttleRoute route;
  final NextShuttleResult result;
  final ShuttleDayType dayType;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final times = route.timesFor(dayType);
    final nextIndex = result.nextIndex;

    final statusLabel = result.endedToday
        ? '明日首班 ${result.nextTime ?? '--:--'}'
        : '下一班 ${result.nextTime}';

    return Panel(
      outlined: true,
      lifted: true,
      padding: const EdgeInsets.all(AppSpace.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: AppTruncatedText(
                  route.name,
                  style: AppTypography.sectionTitle.copyWith(color: p.ink),
                ),
              ),
              const SizedBox(width: AppSpace.xs),
              AppStatusBadge(
                statusLabel,
                tone: result.endedToday
                    ? AppStatusTone.neutral
                    : AppStatusTone.accent,
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            route.note,
            style: AppTypography.caption.copyWith(color: p.muted),
          ),
          const SizedBox(height: AppSpace.md),
          Text(
            '${dayType.label}发车时刻（共 ${times.length} 班）',
            style: AppTypography.caption.copyWith(
              color: p.muted,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: AppSpace.xs),
          Wrap(
            spacing: AppSpace.xs,
            runSpacing: AppSpace.xs,
            children: [
              for (var i = 0; i < times.length; i++)
                _DepartureTimeTag(
                  time: times[i],
                  state: nextIndex == null
                      ? _DepartureSlotState.passed
                      : i < nextIndex
                      ? _DepartureSlotState.passed
                      : i == nextIndex
                      ? _DepartureSlotState.next
                      : _DepartureSlotState.upcoming,
                ),
            ],
          ),
          const SizedBox(height: AppSpace.md),
          Divider(height: 1, thickness: 1, color: p.divider),
          const SizedBox(height: AppSpace.sm),
          Text(
            '乘车点与途经站序（${route.stops.length} 站）',
            style: AppTypography.caption.copyWith(
              color: p.muted,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: AppSpace.xs),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              for (var i = 0; i < route.stops.length; i++) ...[
                _StopPill(
                  name: route.stops[i],
                  isOrigin: i == 0,
                  isDestination: i == route.stops.length - 1,
                ),
                if (i < route.stops.length - 1)
                  Icon(AppIcons.right, size: 12, color: p.subtle),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

enum _DepartureSlotState { passed, next, upcoming }

class _DepartureTimeTag extends StatelessWidget {
  const _DepartureTimeTag({required this.time, required this.state});

  final String time;
  final _DepartureSlotState state;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final background = switch (state) {
      _DepartureSlotState.next => p.accentSoft,
      _DepartureSlotState.upcoming => p.pillMuted,
      _DepartureSlotState.passed => p.insetSurface,
    };
    final border = switch (state) {
      _DepartureSlotState.next => p.accentRim,
      _DepartureSlotState.upcoming => p.border,
      _DepartureSlotState.passed => p.divider,
    };
    final textColor = switch (state) {
      _DepartureSlotState.next => p.primary,
      _DepartureSlotState.upcoming => p.ink,
      _DepartureSlotState.passed => p.subtle,
    };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(AppRadii.control),
        border: Border.all(color: border),
      ),
      child: Text(
        time,
        style: AppTypography.control.copyWith(
          color: textColor,
          fontWeight: state == _DepartureSlotState.next
              ? FontWeight.w600
              : FontWeight.w500,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    );
  }
}

class _StopPill extends StatelessWidget {
  const _StopPill({
    required this.name,
    required this.isOrigin,
    required this.isDestination,
  });

  final String name;
  final bool isOrigin;
  final bool isDestination;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final terminal = isOrigin || isDestination;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: terminal ? p.accentSoft : p.insetSurface,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: terminal ? p.accentRim : p.divider),
      ),
      child: Text(
        name,
        style: AppTypography.caption.copyWith(
          color: terminal ? p.primary : p.inkBody,
          fontWeight: terminal ? FontWeight.w600 : FontWeight.w400,
        ),
      ),
    );
  }
}

class _OfficialAndRulesSection extends StatelessWidget {
  const _OfficialAndRulesSection({
    required this.compact,
    required this.onOpenOfficial,
  });

  final bool compact;
  final VoidCallback onOpenOfficial;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final officialButton = AppButton(
      label: '查看官方最新班车时刻',
      icon: AppIcons.externalLink,
      kind: AppButtonKind.secondary,
      compact: !compact,
      onPressed: onOpenOfficial,
    );

    return SettingsSection(
      padTop: false,
      hasLeading: false,
      children: [
        AppDisclosure(
          headerKey: const ValueKey('shuttle-rules-disclosure-header'),
          title: '学生乘车须知与说明',
          subtitle: '教职工优先，有余座时学生可在末站排队刷卡乘车',
          children: [
            for (var i = 0; i < shuttleStudentBoardingRules.length; i++) ...[
              if (i > 0) const SizedBox(height: AppSpace.xs),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${i + 1}.',
                    style: AppTypography.caption.copyWith(
                      color: p.muted,
                      fontWeight: FontWeight.w600,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  const SizedBox(width: AppSpace.xs),
                  Expanded(
                    child: Text(
                      shuttleStudentBoardingRules[i],
                      style: AppTypography.body.copyWith(
                        fontSize: 13,
                        color: p.inkBody,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
        if (compact)
          Padding(
            padding: const EdgeInsets.all(AppSpace.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  '翔安校区管委会班车公告',
                  style: AppTypography.body.copyWith(
                    color: p.ink,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '核对最新教学周调整与节假日安排',
                  style: AppTypography.caption.copyWith(color: p.muted),
                ),
                const SizedBox(height: AppSpace.sm),
                officialButton,
              ],
            ),
          )
        else
          SettingsRow(
            title: '翔安校区管委会班车公告',
            subtitle: '核对最新教学周调整与节假日安排',
            trailing: officialButton,
          ),
      ],
    );
  }
}
