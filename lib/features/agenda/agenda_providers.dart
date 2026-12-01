import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xmu_rollcall/features/auth/auth_controller.dart';
import 'package:xmu_rollcall/features/campus/campus_summary_providers.dart';
import 'package:xmu_rollcall/features/campus_card/campus_card_models.dart';
import 'package:xmu_rollcall/features/campus_card/electricity_provider.dart';
import 'package:xmu_rollcall/features/exams/exam_cache.dart';
import 'package:xmu_rollcall/features/exams/exam_models.dart';
import 'package:xmu_rollcall/features/homework/homework_models.dart';
import 'package:xmu_rollcall/features/rollcall/rollcall_account.dart';
import 'package:xmu_rollcall/features/schedule/academic_schedule.dart';
import 'package:xmu_rollcall/features/schedule/semester_preferences.dart';

import 'agenda_models.dart';

/// Injectable clock for agenda aggregation and tests.
final agendaNowProvider = Provider<DateTime Function()>((ref) => DateTime.now);

const double kAgendaLowElectricityBalance = 15.0;
const double kAgendaLowElectricityKwh = 15.0;

/// Pure local aggregation of cached timetable, homework, and exam entries.
List<AgendaItem> buildAgendaItems({
  required DateTime now,
  AcademicSchedule? schedule,
  List<HomeworkItem> homework = const [],
  ExamSnapshot? exams,
  Duration pastWindow = const Duration(hours: 6),
  Duration classWindow = const Duration(days: 14),
  Duration homeworkWindow = const Duration(days: 30),
  Duration examWindow = const Duration(days: 45),
}) {
  final items = <AgendaItem>[];
  final seenIds = <String>{};
  final cutoffPast = now.subtract(pastWindow);

  void addUnique(AgendaItem item) {
    if (seenIds.add(item.id)) {
      items.add(item);
    }
  }

  if (schedule != null) {
    final classCutoff = now.add(classWindow);
    final anchor = DateTime(
      schedule.monday.year,
      schedule.monday.month,
      schedule.monday.day,
    );
    for (final row in schedule.rows) {
      if (row.weekday < 1 || row.weekday > 7 || row.weeks.isEmpty) continue;
      if (row.startMinute >= row.endMinute) continue;
      final periodLabel = row.firstPeriod > 0 && row.lastPeriod >= row.firstPeriod
          ? (row.firstPeriod == row.lastPeriod
                ? '第${row.firstPeriod}节'
                : '第${row.firstPeriod}-${row.lastPeriod}节')
          : '';
      final subtitleParts = <String>[
        if (periodLabel.isNotEmpty) periodLabel,
        if (row.instructor.trim().isNotEmpty) row.instructor.trim(),
      ];
      for (final week in row.weeks) {
        if (week < 1) continue;
        final day = anchor.add(Duration(days: (week - 1) * 7 + row.weekday - 1));
        final startAt = DateTime(
          day.year,
          day.month,
          day.day,
          row.startMinute ~/ 60,
          row.startMinute % 60,
        );
        final endAt = DateTime(
          day.year,
          day.month,
          day.day,
          row.endMinute ~/ 60,
          row.endMinute % 60,
        );
        if (!endAt.isAfter(cutoffPast) || startAt.isAfter(classCutoff)) {
          continue;
        }
        final dayKey =
            '${day.year}${day.month.toString().padLeft(2, '0')}${day.day.toString().padLeft(2, '0')}';
        addUnique(
          AgendaItem(
            id: 'class:${row.groupKey}:$dayKey:${row.startMinute}',
            title: row.courseName.trim().isNotEmpty
                ? row.courseName.trim()
                : row.courseId,
            subtitle: subtitleParts.join(' '),
            location: row.room.trim(),
            startAt: startAt,
            endAt: endAt,
            kind: AgendaItemKind.classSession,
            urgent: false,
          ),
        );
      }
    }
  }

  final homeworkCutoff = now.add(homeworkWindow);
  for (final hw in homework) {
    if (!hw.isHomework || hw.closed == true || hw.isSubmitted) continue;
    final dueAt = hw.dueAt?.toLocal();
    if (dueAt == null) continue;
    if (!dueAt.isAfter(cutoffPast) || dueAt.isAfter(homeworkCutoff)) continue;
    final remaining = dueAt.difference(now);
    final urgent = !remaining.isNegative && remaining <= const Duration(hours: 24);
    addUnique(
      AgendaItem(
        id: 'homework:${hw.id}',
        title: hw.title.trim().isNotEmpty ? hw.title.trim() : '未命名作业',
        subtitle: hw.courseName.trim().isNotEmpty ? hw.courseName.trim() : '待提交作业',
        location: '',
        startAt: dueAt,
        endAt: dueAt.add(const Duration(minutes: 30)),
        kind: AgendaItemKind.homeworkDue,
        urgent: urgent,
      ),
    );
  }

  if (exams != null) {
    final examCutoff = now.add(examWindow);
    for (final exam in exams.exams) {
      final date = exam.date;
      if (date == null) continue;
      final startAt =
          exam.start?.toLocal() ?? DateTime(date.year, date.month, date.day, 8, 30);
      final endAt =
          exam.end?.toLocal() ?? startAt.add(const Duration(hours: 2));
      if (!endAt.isAfter(cutoffPast) || startAt.isAfter(examCutoff)) continue;
      final remaining = startAt.difference(now);
      final urgent = !remaining.isNegative && remaining <= const Duration(days: 3);
      final locationParts = <String>[
        if (exam.room.trim().isNotEmpty) exam.room.trim(),
        if (exam.seat.trim().isNotEmpty) '${exam.seat.trim()}号座',
      ];
      final subtitleParts = <String>[
        if (exam.name.trim().isNotEmpty) exam.name.trim(),
        if (exam.mode.trim().isNotEmpty) exam.mode.trim(),
      ];
      addUnique(
        AgendaItem(
          id: 'exam:${exam.id}',
          title: exam.course.trim().isNotEmpty ? exam.course.trim() : '考试安排',
          subtitle: subtitleParts.isNotEmpty ? subtitleParts.join(' ') : '课程考试',
          location: locationParts.join(' '),
          startAt: startAt,
          endAt: endAt,
          kind: AgendaItemKind.exam,
          urgent: urgent,
        ),
      );
    }
  }

  items.sort((a, b) {
    final cmp = a.startAt.compareTo(b.startAt);
    if (cmp != 0) return cmp;
    final kindCmp = a.kind.index.compareTo(b.kind.index);
    if (kindCmp != 0) return kindCmp;
    return a.title.compareTo(b.title);
  });

  return items;
}

/// Builds concise, zero-disturbance nudges for imminent deadlines and alerts.
List<AgendaNudge> buildAgendaNudges({
  required DateTime now,
  required List<AgendaItem> items,
  Map<CardElectricRoomKind, ElectricReading> electricity = const {},
}) {
  final nudges = <AgendaNudge>[];

  final urgentHomework = items
      .where(
        (item) =>
            item.kind == AgendaItemKind.homeworkDue &&
            !item.startAt.isBefore(now) &&
            item.startAt.difference(now) <= const Duration(hours: 24),
      )
      .toList()
    ..sort((a, b) => a.startAt.compareTo(b.startAt));

  for (final hw in urgentHomework) {
    nudges.add(
      AgendaNudge(
        id: 'nudge:${hw.id}',
        title: hw.title,
        detail: '${formatRelativeCountdown(hw.startAt.difference(now))}截止',
        kind: AgendaItemKind.homeworkDue,
        urgent: true,
        dueAt: hw.startAt,
      ),
    );
  }

  final upcomingExams = items
      .where(
        (item) =>
            item.kind == AgendaItemKind.exam &&
            !item.startAt.isBefore(now) &&
            item.startAt.difference(now) <= const Duration(days: 3),
      )
      .toList()
    ..sort((a, b) => a.startAt.compareTo(b.startAt));

  for (final exam in upcomingExams) {
    nudges.add(
      AgendaNudge(
        id: 'nudge:${exam.id}',
        title: '${exam.title} 考试',
        detail: '${formatRelativeCountdown(exam.startAt.difference(now))}开始',
        kind: AgendaItemKind.exam,
        urgent: exam.startAt.difference(now) <= const Duration(hours: 24),
        dueAt: exam.startAt,
      ),
    );
  }

  for (final entry in electricity.entries) {
    final reading = entry.value;
    if (reading.balance < kAgendaLowElectricityBalance ||
        reading.kwh < kAgendaLowElectricityKwh) {
      nudges.add(
        AgendaNudge(
          id: 'nudge:electric:${entry.key.name}',
          title: '${entry.key.label}电费偏低',
          detail:
              '剩余 ${reading.kwh.toStringAsFixed(1)} 度 余额 ${reading.balance.toStringAsFixed(2)} 元',
          kind: AgendaItemKind.alert,
          urgent: reading.balance < 5.0 || reading.kwh < 5.0,
        ),
      );
    }
  }

  return nudges;
}

/// Formats a positive duration into concise Chinese countdown copy.
String formatRelativeCountdown(Duration remaining) {
  if (remaining.isNegative || remaining.inMinutes < 1) {
    return '即将';
  }
  if (remaining.inDays >= 1) {
    final days = remaining.inDays;
    final hours = remaining.inHours % 24;
    return hours > 0 ? '$days天$hours小时后' : '$days天后';
  }
  if (remaining.inHours >= 1) {
    final hours = remaining.inHours;
    final minutes = remaining.inMinutes % 60;
    return minutes > 0 ? '$hours小时$minutes分后' : '$hours小时后';
  }
  return '${remaining.inMinutes}分钟后';
}

/// Read-only local exam cache snapshot. Never triggers network or login.
final agendaCachedExamsProvider = FutureProvider.autoDispose<ExamSnapshot?>((
  ref,
) async {
  final auth = ref.watch(authControllerProvider);
  final selected = ref.watch(selectedRollcallAccountProvider);
  final owner = auth.profile?.id;
  if (!auth.isSignedIn || owner == null || owner == 0) return null;
  final uid = selected ?? owner;
  final now = ref.watch(agendaNowProvider)();
  final prefs = await SharedPreferences.getInstance();
  return readExamCache(prefs, owner, uid, currentSemester(now));
});

/// Aggregated upcoming agenda items from purely local caches (zero HTTP).
final agendaItemsProvider = FutureProvider.autoDispose<List<AgendaItem>>((
  ref,
) async {
  final now = ref.watch(agendaNowProvider)();
  final cached = await ref.watch(campusCachedDataProvider.future);
  final exams = await ref.watch(agendaCachedExamsProvider.future);
  return buildAgendaItems(
    now: now,
    schedule: cached.schedule,
    homework: cached.homework,
    exams: exams,
  );
});

/// Zero-disturbance dynamic nudges: returns empty list when nothing is urgent.
final agendaNudgesProvider = Provider.autoDispose<List<AgendaNudge>>((ref) {
  final items = ref.watch(agendaItemsProvider).valueOrNull;
  if (items == null) return const [];
  final now = ref.watch(agendaNowProvider)();
  final electricity = ref.watch(cachedElectricityProvider).valueOrNull ?? const {};
  return buildAgendaNudges(
    now: now,
    items: items,
    electricity: electricity,
  );
});
