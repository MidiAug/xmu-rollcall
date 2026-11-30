import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:xmu_rollcall/core/theme/app_tokens.dart';

/// Parses `YYYY-MM-DD` (or ISO prefix) into a local date, or null if invalid.
DateTime? parseIsoDateOrNull(String raw) {
  final match = RegExp(r'^(\d{4})-(\d{2})-(\d{2})').firstMatch(raw.trim());
  if (match == null) return null;
  final y = int.parse(match[1]!);
  final m = int.parse(match[2]!);
  final d = int.parse(match[3]!);
  final dt = DateTime(y, m, d);
  if (dt.year != y || dt.month != m || dt.day != d) return null;
  return dt;
}

/// Returns a short relative day tag (`今天`, `明天`, `后天`, `N天后`) when near [now].
String? formatRelativeDayTag(DateTime date, DateTime now, {int maxDays = 30}) {
  final target = DateTime(date.year, date.month, date.day);
  final today = DateTime(now.year, now.month, now.day);
  final diff = target.difference(today).inDays;
  if (diff == 0) return '今天';
  if (diff == 1) return '明天';
  if (diff == 2) return '后天';
  if (diff > 2 && diff <= maxDays) return '$diff天后';
  return null;
}

/// Formats `YYYY-MM-DD` for date selectors, highlighting today/tomorrow/day-after.
String formatRelativeDateOption(String isoDate, DateTime now) {
  final date = parseIsoDateOrNull(isoDate);
  if (date == null) return isoDate;
  final mm = date.month.toString().padLeft(2, '0');
  final dd = date.day.toString().padLeft(2, '0');
  final tag = formatRelativeDayTag(date, now, maxDays: 2);
  if (tag != null) return '$tag $mm/$dd';
  final wd = '周${'一二三四五六日'[date.weekday - 1]}';
  return '$mm/$dd $wd';
}

/// Determinate academic progress; overview and category rows share one track.
class AppProgressMeter extends StatelessWidget {
  const AppProgressMeter({super.key, required this.value, required this.label});
  final double value;
  final String label;
  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final fraction = value.clamp(0.0, 1.0);
    return LinearProgressIndicator(
      value: fraction,
      minHeight: 6,
      color: p.dataAccent,
      backgroundColor: p.isDark ? p.pillMuted : p.track,
      borderRadius: BorderRadius.circular(AppRadii.input),
      semanticsLabel: label,
      semanticsValue: '${(fraction * 100).round()}%',
    );
  }
}

/// A measured value and its label, without a separate tile for every number.
class AppMetric extends StatelessWidget {
  const AppMetric({
    super.key,
    required this.value,
    required this.label,
    this.valueSize = 24,
    this.valueColor,
    this.inset = false,
  });
  final String value, label;
  final double valueSize;
  final Color? valueColor;
  final bool inset;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(label, style: TextStyle(color: p.muted, fontSize: 12)),
        const SizedBox(height: 5),
        Text(
          value,
          style: TextStyle(
            color: valueColor ?? p.ink,
            fontSize: valueSize,
            height: 1.25,
            fontWeight: FontWeight.w600,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ],
    );
    return inset
        ? Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: p.subWell,
              borderRadius: BorderRadius.circular(AppRadii.subWell),
              border: Border.all(color: p.subWellRim),
            ),
            child: content,
          )
        : content;
  }
}

/// Lightweight ring gauge for completion ratios without heavy chart dependencies.
class AppRingChart extends StatelessWidget {
  const AppRingChart({
    super.key,
    required this.progress,
    this.size = 76,
    this.strokeWidth = 7,
    this.color,
    this.trackColor,
    this.center,
    this.semanticsLabel,
  });

  final double progress;
  final double size;
  final double strokeWidth;
  final Color? color;
  final Color? trackColor;
  final Widget? center;
  final String? semanticsLabel;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final clamped = progress.clamp(0.0, 1.0);
    return Semantics(
      label: semanticsLabel,
      value: '${(clamped * 100).round()}%',
      child: SizedBox(
        width: size,
        height: size,
        child: Stack(
          alignment: Alignment.center,
          children: [
            CustomPaint(
              size: Size.square(size),
              painter: _RingChartPainter(
                progress: clamped,
                strokeWidth: strokeWidth,
                color: color ?? p.dataAccent,
                trackColor: trackColor ?? (p.isDark ? p.pillMuted : p.track),
              ),
            ),
            ?center,
          ],
        ),
      ),
    );
  }
}

class _RingChartPainter extends CustomPainter {
  const _RingChartPainter({
    required this.progress,
    required this.strokeWidth,
    required this.color,
    required this.trackColor,
  });

  final double progress;
  final double strokeWidth;
  final Color color;
  final Color trackColor;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = (math.min(size.width, size.height) - strokeWidth) / 2;
    if (radius <= 0) return;
    final rect = Rect.fromCircle(center: center, radius: radius);
    final trackPaint = Paint()
      ..color = trackColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth;
    canvas.drawArc(rect, 0, math.pi * 2, false, trackPaint);
    if (progress <= 0) return;
    final activePaint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(
      rect,
      -math.pi / 2,
      math.pi * 2 * progress,
      false,
      activePaint,
    );
  }

  @override
  bool shouldRepaint(_RingChartPainter old) =>
      old.progress != progress ||
      old.strokeWidth != strokeWidth ||
      old.color != color ||
      old.trackColor != trackColor;
}

class AppStackedSegment {
  const AppStackedSegment({
    required this.label,
    required this.value,
    required this.color,
  });
  final String label;
  final double value;
  final Color color;
}

/// Multi-segment horizontal proportion bar with an optional compact legend.
class AppStackedBar extends StatelessWidget {
  const AppStackedBar({
    super.key,
    required this.segments,
    this.height = 8,
    this.showLegend = true,
  });

  final List<AppStackedSegment> segments;
  final double height;
  final bool showLegend;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final active = segments.where((s) => s.value > 0).toList(growable: false);
    final total = active.fold<double>(0, (sum, s) => sum + s.value);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(height / 2),
          child: SizedBox(
            height: height,
            child: total <= 0 || active.isEmpty
                ? ColoredBox(color: p.isDark ? p.pillMuted : p.track)
                : Row(
                    children: [
                      for (final (i, seg) in active.indexed) ...[
                        if (i > 0)
                          SizedBox(
                            width: 2,
                            child: ColoredBox(color: p.surface),
                          ),
                        Expanded(
                          flex: math.max(1, (seg.value * 1000).round()),
                          child: ColoredBox(
                            color: seg.color,
                            child: const SizedBox.expand(),
                          ),
                        ),
                      ],
                    ],
                  ),
          ),
        ),
        if (showLegend && active.isNotEmpty) ...[
          const SizedBox(height: 8),
          Wrap(
            spacing: 14,
            runSpacing: 6,
            children: [
              for (final seg in active)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        color: seg.color,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 5),
                    Text(
                      seg.label,
                      style: AppTypography.caption.copyWith(
                        fontSize: 11.5,
                        color: p.muted,
                      ),
                    ),
                  ],
                ),
            ],
          ),
        ],
      ],
    );
  }
}
