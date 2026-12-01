import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'shuttle_models.dart';

/// User preference prefix for shuttle settings (excluded from remote caches).
const shuttlePrefsPrefix = 'shuttle_prefs_v1_';
const _directionPrefKey = '${shuttlePrefsPrefix}direction';

/// Injectable clock for deterministic schedule countdown calculations and tests.
final shuttleClockProvider = Provider<DateTime Function()>(
  (ref) => DateTime.now,
);

/// Parses `HH:mm` into a `(hour, minute)` record, or null if malformed.
(int, int)? _parseHourMinute(String raw) {
  final parts = raw.trim().split(':');
  if (parts.length != 2) return null;
  final hour = int.tryParse(parts[0]);
  final minute = int.tryParse(parts[1]);
  if (hour == null || minute == null) return null;
  if (hour < 0 || hour > 23 || minute < 0 || minute > 59) return null;
  return (hour, minute);
}

/// Computes the next departure and remaining minutes for [route] at [now].
NextShuttleResult computeNextShuttle(
  ShuttleRoute route,
  DateTime now,
  ShuttleDayType dayType,
) {
  final times = route.timesFor(dayType);
  if (times.isEmpty) {
    return const NextShuttleResult(
      nextTime: null,
      remainingMinutes: null,
      endedToday: true,
    );
  }

  for (var i = 0; i < times.length; i++) {
    final parsed = _parseHourMinute(times[i]);
    if (parsed == null) continue;
    final departure = DateTime(
      now.year,
      now.month,
      now.day,
      parsed.$1,
      parsed.$2,
    );
    if (!departure.isBefore(now)) {
      final remaining = (departure.difference(now).inSeconds / 60).ceil();
      return NextShuttleResult(
        nextTime: times[i],
        remainingMinutes: remaining,
        endedToday: false,
        nextIndex: i,
      );
    }
  }

  final firstParsed = _parseHourMinute(times.first);
  if (firstParsed == null) {
    return const NextShuttleResult(
      nextTime: null,
      remainingMinutes: null,
      endedToday: true,
    );
  }
  final tomorrowFirst = DateTime(
    now.year,
    now.month,
    now.day + 1,
    firstParsed.$1,
    firstParsed.$2,
  );
  final remaining = (tomorrowFirst.difference(now).inSeconds / 60).ceil();
  return NextShuttleResult(
    nextTime: times.first,
    remainingMinutes: remaining,
    endedToday: true,
  );
}

/// Picks the soonest upcoming departure across [routes] for the Hero summary.
({ShuttleRoute route, NextShuttleResult result})? computeSoonestShuttle(
  List<ShuttleRoute> routes,
  DateTime now,
  ShuttleDayType dayType,
) {
  ({ShuttleRoute route, NextShuttleResult result})? best;
  for (final route in routes) {
    final result = computeNextShuttle(route, now, dayType);
    if (result.nextTime == null || result.remainingMinutes == null) continue;
    if (best == null) {
      best = (route: route, result: result);
      continue;
    }
    final bestEnded = best.result.endedToday;
    if (bestEnded && !result.endedToday) {
      best = (route: route, result: result);
      continue;
    }
    if (bestEnded == result.endedToday &&
        result.remainingMinutes! < best.result.remainingMinutes!) {
      best = (route: route, result: result);
    }
  }
  return best;
}

/// Persists the user's preferred shuttle direction across sessions.
final shuttleDirectionProvider =
    StateNotifierProvider<ShuttleDirectionController, ShuttleDirection>(
      (ref) => ShuttleDirectionController(),
    );

class ShuttleDirectionController extends StateNotifier<ShuttleDirection> {
  ShuttleDirectionController() : super(ShuttleDirection.simingToXiangan) {
    unawaited(_load());
  }

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString(_directionPrefKey);
    if (saved == null || !mounted) return;
    final matched = ShuttleDirection.values.where((d) => d.name == saved);
    if (matched.isNotEmpty) {
      state = matched.first;
    }
  }

  Future<void> setDirection(ShuttleDirection direction) async {
    if (state == direction) return;
    state = direction;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_directionPrefKey, direction.name);
  }
}

/// Active schedule day type, defaulting to today's weekday/weekend type.
final shuttleDayTypeProvider = StateProvider<ShuttleDayType>(
  (ref) => ShuttleDayType.fromDate(ref.read(shuttleClockProvider)()),
);
