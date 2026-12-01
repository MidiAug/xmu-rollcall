import 'package:flutter/foundation.dart';

/// Travel direction between Siming and Xiang'an campuses.
enum ShuttleDirection {
  simingToXiangan(
    label: '思明去翔安',
    originCampus: '思明校区',
    destinationCampus: '翔安校区',
  ),
  xianganToSiming(
    label: '翔安回思明',
    originCampus: '翔安校区',
    destinationCampus: '思明校区',
  );

  const ShuttleDirection({
    required this.label,
    required this.originCampus,
    required this.destinationCampus,
  });

  final String label;
  final String originCampus;
  final String destinationCampus;
}

/// Schedule type for weekdays versus weekends and public holidays.
enum ShuttleDayType {
  weekday(label: '工作日'),
  weekend(label: '双休及节假日');

  const ShuttleDayType({required this.label});

  final String label;

  static ShuttleDayType fromDate(DateTime date) =>
      date.weekday == DateTime.saturday || date.weekday == DateTime.sunday
      ? ShuttleDayType.weekend
      : ShuttleDayType.weekday;
}

/// One campus shuttle route with ordered boarding stops and reference times.
@immutable
class ShuttleRoute {
  const ShuttleRoute({
    required this.id,
    required this.name,
    required this.direction,
    required this.stops,
    required this.weekdayTimes,
    required this.weekendTimes,
    required this.note,
  });

  final String id;
  final String name;
  final ShuttleDirection direction;
  final List<String> stops;
  final List<String> weekdayTimes;
  final List<String> weekendTimes;
  final String note;

  List<String> timesFor(ShuttleDayType dayType) =>
      dayType == ShuttleDayType.weekday ? weekdayTimes : weekendTimes;
}

/// Next departure calculation result for a route at a specific moment.
@immutable
class NextShuttleResult {
  const NextShuttleResult({
    required this.nextTime,
    required this.remainingMinutes,
    required this.endedToday,
    this.nextIndex,
  });

  /// Upcoming departure time in `HH:mm`. When [endedToday] is true, this holds
  /// the first departure time of the next day (or null if schedule is empty).
  final String? nextTime;

  /// Minutes remaining until [nextTime], or null when schedule is empty.
  final int? remainingMinutes;

  /// Whether all departures for today have already passed.
  final bool endedToday;

  /// Index of the upcoming departure within today's timetable, or null when
  /// [endedToday] is true.
  final int? nextIndex;
}

/// Formats a minute countdown into concise Chinese text.
String formatShuttleCountdown(int minutes) {
  if (minutes <= 0) return '即将发车';
  if (minutes < 60) return '$minutes 分钟';
  final hours = minutes ~/ 60;
  final mins = minutes % 60;
  if (mins == 0) return '$hours 小时';
  return '$hours 小时 $mins 分';
}
