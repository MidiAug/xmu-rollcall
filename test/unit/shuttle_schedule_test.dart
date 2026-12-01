import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xmu_rollcall/features/shuttle/shuttle_models.dart';
import 'package:xmu_rollcall/features/shuttle/shuttle_providers.dart';
import 'package:xmu_rollcall/features/shuttle/shuttle_schedule_data.dart';

void main() {
  final eastToXiangan = shuttleRoutes.firstWhere(
    (route) => route.id == 'siming_east_to_xiangan',
  );
  final eastToSiming = shuttleRoutes.firstWhere(
    (route) => route.id == 'xiangan_to_siming_east',
  );

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  group('computeNextShuttle', () {
    test('returns first bus and countdown before first departure', () {
      final now = DateTime(2026, 11, 30, 6, 10);
      final result = computeNextShuttle(
        eastToXiangan,
        now,
        ShuttleDayType.weekday,
      );

      expect(result.endedToday, isFalse);
      expect(result.nextTime, '06:40');
      expect(result.remainingMinutes, 30);
      expect(result.nextIndex, 0);
      expect(formatShuttleCountdown(result.remainingMinutes!), '30 分钟');
    });

    test('returns upcoming bus between departures and handles exact match', () {
      final between = computeNextShuttle(
        eastToXiangan,
        DateTime(2026, 11, 30, 7, 5),
        ShuttleDayType.weekday,
      );
      expect(between.endedToday, isFalse);
      expect(between.nextTime, '07:30');
      expect(between.remainingMinutes, 25);
      expect(between.nextIndex, 2);

      final exact = computeNextShuttle(
        eastToXiangan,
        DateTime(2026, 11, 30, 7, 30),
        ShuttleDayType.weekday,
      );
      expect(exact.endedToday, isFalse);
      expect(exact.nextTime, '07:30');
      expect(exact.remainingMinutes, 0);
      expect(formatShuttleCountdown(exact.remainingMinutes!), '即将发车');
    });

    test('marks endedToday and points to tomorrow first bus after last bus', () {
      final afterLast = computeNextShuttle(
        eastToXiangan,
        DateTime(2026, 11, 30, 22, 0),
        ShuttleDayType.weekday,
      );

      expect(afterLast.endedToday, isTrue);
      expect(afterLast.nextTime, '06:40');
      expect(afterLast.remainingMinutes, 520);
      expect(afterLast.nextIndex, isNull);
      expect(formatShuttleCountdown(afterLast.remainingMinutes!), '8 小时 40 分');
    });

    test('respects weekday vs weekend schedule and opposite direction', () {
      final now = DateTime(2026, 11, 28, 7, 45);
      final weekendEast = computeNextShuttle(
        eastToXiangan,
        now,
        ShuttleDayType.weekend,
      );
      expect(weekendEast.endedToday, isFalse);
      expect(weekendEast.nextTime, '09:00');
      expect(weekendEast.remainingMinutes, 75);
      expect(formatShuttleCountdown(weekendEast.remainingMinutes!), '1 小时 15 分');

      final returnBus = computeNextShuttle(
        eastToSiming,
        DateTime(2026, 11, 30, 17, 10),
        ShuttleDayType.weekday,
      );
      expect(returnBus.endedToday, isFalse);
      expect(returnBus.nextTime, '17:40');
      expect(returnBus.remainingMinutes, 30);
    });
  });

  group('computeSoonestShuttle and preferences', () {
    test('picks soonest departure across routes in the same direction', () {
      final routes = shuttleRoutesForDirection(
        ShuttleDirection.simingToXiangan,
      );
      final soonest = computeSoonestShuttle(
        routes,
        DateTime(2026, 11, 30, 7, 10),
        ShuttleDayType.weekday,
      );

      expect(soonest, isNotNull);
      expect(soonest!.route.id, 'siming_qianpu_to_xiangan');
      expect(soonest.result.nextTime, '07:20');
      expect(soonest.result.remainingMinutes, 10);
    });

    test('persists preferred direction under shuttle_prefs_v1_ prefix', () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      expect(
        container.read(shuttleDirectionProvider),
        ShuttleDirection.simingToXiangan,
      );
      await container
          .read(shuttleDirectionProvider.notifier)
          .setDirection(ShuttleDirection.xianganToSiming);

      final prefs = await SharedPreferences.getInstance();
      expect(
        prefs.getString('${shuttlePrefsPrefix}direction'),
        ShuttleDirection.xianganToSiming.name,
      );

      final restored = ProviderContainer();
      addTearDown(restored.dispose);
      restored.read(shuttleDirectionProvider);
      await Future<void>.delayed(Duration.zero);
      expect(
        restored.read(shuttleDirectionProvider),
        ShuttleDirection.xianganToSiming,
      );
    });

    test('derives default day type from injected clock', () {
      final weekdayContainer = ProviderContainer(
        overrides: [
          shuttleClockProvider.overrideWithValue(
            () => DateTime(2026, 11, 30, 8, 0),
          ),
        ],
      );
      addTearDown(weekdayContainer.dispose);
      expect(
        weekdayContainer.read(shuttleDayTypeProvider),
        ShuttleDayType.weekday,
      );

      final weekendContainer = ProviderContainer(
        overrides: [
          shuttleClockProvider.overrideWithValue(
            () => DateTime(2026, 11, 29, 8, 0),
          ),
        ],
      );
      addTearDown(weekendContainer.dispose);
      expect(
        weekendContainer.read(shuttleDayTypeProvider),
        ShuttleDayType.weekend,
      );
    });
  });
}
