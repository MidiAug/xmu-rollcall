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
import 'package:xmu_rollcall/features/schedule/academic_meetings.dart';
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
    for (final occ in _mergeScheduleClassOccurrences(schedule)) {
      final startAt = DateTime(
        occ.day.year,
        occ.day.month,
        occ.day.day,
        occ.startMinute ~/ 60,
        occ.startMinute % 60,
      );
      final endAt = DateTime(
        occ.day.year,
        occ.day.month,
        occ.day.day,
        occ.endMinute ~/ 60,
        occ.endMinute % 60,
      );
      if (!endAt.isAfter(cutoffPast) || startAt.isAfter(classCutoff)) {
        continue;
      }
      final periodLabel = occ.firstPeriod > 0 && occ.lastPeriod >= occ.firstPeriod
          ? (occ.firstPeriod == occ.lastPeriod
                ? '第${occ.firstPeriod}节'
                : '第${occ.firstPeriod}-${occ.lastPeriod}节')
          : '';
      final instructorLabel = occ.instructors.join('、');
      final subtitleParts = <String>[
        if (periodLabel.isNotEmpty) periodLabel,
        if (instructorLabel.isNotEmpty) instructorLabel,
      ];
      addUnique(
        AgendaItem(
          id: 'class:${occ.courseKey}:${occ.dayKey}:${occ.startMinute}',
          title: occ.title,
          subtitle: subtitleParts.join(' '),
          location: occ.room,
          startAt: startAt,
          endAt: endAt,
          kind: AgendaItemKind.classSession,
          urgent: false,
        ),
      );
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

class _ClassOccurrence {
  _ClassOccurrence({
    required this.courseKey,
    required this.dayKey,
    required this.day,
    required this.title,
    required this.firstPeriod,
    required this.lastPeriod,
    required this.startMinute,
    required this.endMinute,
    required this.room,
    required this.instructors,
  });

  final String courseKey;
  final String dayKey;
  final DateTime day;
  final String title;
  final int firstPeriod;
  final int lastPeriod;
  final int startMinute;
  final int endMinute;
  final String room;
  final List<String> instructors;
}

List<String> _splitInstructors(String raw) {
  if (raw.trim().isEmpty) return const [];
  final result = <String>[];
  for (final part in raw.split(RegExp(r'[,，、]'))) {
    final trimmed = part.trim();
    if (trimmed.isNotEmpty && !result.contains(trimmed)) {
      result.add(trimmed);
    }
  }
  return result;
}

List<String> _mergeInstructorLists(List<String> a, List<String> b) {
  if (b.isEmpty) return a;
  final merged = List<String>.of(a);
  for (final name in b) {
    if (!merged.contains(name)) {
      merged.add(name);
    }
  }
  return merged;
}

bool _canMergeClassOccurrences(_ClassOccurrence prev, _ClassOccurrence curr) {
  if (prev.room != curr.room) return false;
  final hasPeriods =
      prev.firstPeriod > 0 &&
      prev.lastPeriod >= prev.firstPeriod &&
      curr.firstPeriod > 0 &&
      curr.lastPeriod >= curr.firstPeriod;
  if (hasPeriods) {
    final crossesRest =
        (prev.lastPeriod <= 4 && curr.firstPeriod >= 5) ||
        (prev.lastPeriod <= 8 && curr.firstPeriod >= 9);
    if (crossesRest) return false;
    return curr.firstPeriod <= prev.lastPeriod + 1;
  }
  final crossesNoon =
      prev.endMinute <= 12 * 60 && curr.startMinute >= 13 * 60;
  final crossesEvening =
      prev.endMinute <= 18 * 60 && curr.startMinute >= 18 * 60 + 30;
  if (crossesNoon || crossesEvening) return false;
  return curr.startMinute <= prev.endMinute + 35;
}

List<_ClassOccurrence> _mergeScheduleClassOccurrences(
  AcademicSchedule schedule,
) {
  final anchor = DateTime(
    schedule.monday.year,
    schedule.monday.month,
    schedule.monday.day,
  );
  final slotBuckets =
      <
        String,
        ({
          String courseKey,
          String dayKey,
          DateTime day,
          String title,
          int firstPeriod,
          int lastPeriod,
          int startMinute,
          int endMinute,
          Set<String> rooms,
          List<String> instructors,
        })
      >{};

  for (final row in schedule.rows) {
    if (row.weekday < 1 || row.weekday > 7 || row.weeks.isEmpty) continue;
    if (row.startMinute >= row.endMinute) continue;
    final courseKey = row.courseId.trim().isNotEmpty
        ? row.groupKey
        : row.courseName.trim();
    final title = row.courseName.trim().isNotEmpty
        ? row.courseName.trim()
        : row.courseId;
    final rowInstructors = _splitInstructors(row.instructor);
    final room = row.room.trim();

    for (final week in row.weeks) {
      if (week < 1) continue;
      final day = anchor.add(Duration(days: (week - 1) * 7 + row.weekday - 1));
      final dayKey =
          '${day.year}${day.month.toString().padLeft(2, '0')}${day.day.toString().padLeft(2, '0')}';
      final bucketKey =
          '$courseKey|$dayKey|${row.firstPeriod}|${row.lastPeriod}|${row.startMinute}|${row.endMinute}';
      final existing = slotBuckets[bucketKey];
      if (existing == null) {
        slotBuckets[bucketKey] = (
          courseKey: courseKey,
          dayKey: dayKey,
          day: day,
          title: title,
          firstPeriod: row.firstPeriod,
          lastPeriod: row.lastPeriod,
          startMinute: row.startMinute,
          endMinute: row.endMinute,
          rooms: {if (room.isNotEmpty) room},
          instructors: List<String>.of(rowInstructors),
        );
      } else {
        if (room.isNotEmpty) existing.rooms.add(room);
        for (final name in rowInstructors) {
          if (!existing.instructors.contains(name)) {
            existing.instructors.add(name);
          }
        }
      }
    }
  }

  final byCourseDay = <String, List<_ClassOccurrence>>{};
  for (final bucket in slotBuckets.values) {
    final occ = _ClassOccurrence(
      courseKey: bucket.courseKey,
      dayKey: bucket.dayKey,
      day: bucket.day,
      title: bucket.title,
      firstPeriod: bucket.firstPeriod,
      lastPeriod: bucket.lastPeriod,
      startMinute: bucket.startMinute,
      endMinute: bucket.endMinute,
      room: joinAcademicRooms(bucket.rooms),
      instructors: bucket.instructors,
    );
    byCourseDay.putIfAbsent('${occ.courseKey}|${occ.dayKey}', () => []).add(occ);
  }

  final mergedAll = <_ClassOccurrence>[];
  for (final list in byCourseDay.values) {
    list.sort((a, b) {
      final startCmp = a.startMinute.compareTo(b.startMinute);
      if (startCmp != 0) return startCmp;
      final periodCmp = a.firstPeriod.compareTo(b.firstPeriod);
      if (periodCmp != 0) return periodCmp;
      return a.endMinute.compareTo(b.endMinute);
    });
    final merged = <_ClassOccurrence>[];
    for (final curr in list) {
      final prev = merged.lastOrNull;
      if (prev != null && _canMergeClassOccurrences(prev, curr)) {
        merged[merged.length - 1] = _ClassOccurrence(
          courseKey: prev.courseKey,
          dayKey: prev.dayKey,
          day: prev.day,
          title: prev.title,
          firstPeriod: prev.firstPeriod,
          lastPeriod: curr.lastPeriod > prev.lastPeriod
              ? curr.lastPeriod
              : prev.lastPeriod,
          startMinute: prev.startMinute,
          endMinute: curr.endMinute > prev.endMinute
              ? curr.endMinute
              : prev.endMinute,
          room: prev.room,
          instructors: _mergeInstructorLists(
            prev.instructors,
            curr.instructors,
          ),
        );
      } else {
        merged.add(curr);
      }
    }
    mergedAll.addAll(merged);
  }
  return mergedAll;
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
