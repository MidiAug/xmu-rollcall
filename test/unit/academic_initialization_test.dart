import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:xmu_rollcall/app/academic_initialization.dart';

void main() {
  test(
    'initialization runs in order and merges duplicate identity work',
    () async {
      const ownerId = 11;
      int? selectedUid;
      final scheduleGate = Completer<void>();
      final calls = <String>[];
      final coordinator = AcademicInitializationCoordinator(
        currentOwnerId: () => ownerId,
        currentSelectedUid: () => selectedUid,
      );

      Future<void> run() => coordinator.initialize(
        ownerId: 11,
        syncSchedule: (uid, {sso, username, password}) async {
          expect(uid, 11);
          calls.add('schedule');
          await scheduleGate.future;
        },
        loadProfile: (owner, selected) async {
          expect((owner, selected), (11, null));
          calls.add('profile');
        },
        loadProgress: (owner, selected) async {
          expect((owner, selected), (11, null));
          calls.add('progress');
        },
      );

      final first = run();
      final duplicate = run();
      expect(identical(first, duplicate), isTrue);
      expect(calls, ['schedule']);
      scheduleGate.complete();
      await first;
      expect(calls, ['schedule', 'profile', 'progress']);
    },
  );

  test('identity change prevents later stages of the previous queue', () async {
    const ownerId = 11;
    int? selectedUid;
    final scheduleGate = Completer<void>();
    final calls = <String>[];
    final coordinator = AcademicInitializationCoordinator(
      currentOwnerId: () => ownerId,
      currentSelectedUid: () => selectedUid,
    );

    final oldRun = coordinator.initialize(
      ownerId: 11,
      syncSchedule: (uid, {sso, username, password}) async {
        calls.add('schedule');
        await scheduleGate.future;
      },
      loadProfile: (_, _) async => calls.add('profile'),
      loadProgress: (_, _) async => calls.add('progress'),
    );
    selectedUid = 22;
    coordinator.invalidate();
    scheduleGate.complete();
    await oldRun;
    expect(calls, ['schedule']);

    final newRun = coordinator.initialize(
      ownerId: 11,
      syncSchedule: (uid, {sso, username, password}) async =>
          calls.add('new schedule'),
      loadProfile: (_, _) async => calls.add('new profile'),
      loadProgress: (_, _) async => calls.add('new progress'),
    );
    await newRun;
    expect(calls, ['schedule', 'new schedule', 'new profile', 'new progress']);
  });

  test(
    'a failed earlier stage does not suppress independent later stages',
    () async {
      final calls = <String>[];
      final coordinator = AcademicInitializationCoordinator(
        currentOwnerId: () => 11,
        currentSelectedUid: () => null,
      );
      await coordinator.initialize(
        ownerId: 11,
        syncSchedule: (uid, {sso, username, password}) async {
          calls.add('schedule');
          throw StateError('offline');
        },
        loadProfile: (_, _) async {
          calls.add('profile');
          throw StateError('profile unavailable');
        },
        loadProgress: (_, _) async => calls.add('progress'),
      );
      expect(calls, ['schedule', 'profile', 'progress']);
    },
  );
}
