import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xmu_rollcall/app/providers.dart';
import 'package:xmu_rollcall/core/storage/secure_store.dart';
import 'package:xmu_rollcall/features/academic/academic_access.dart';
import 'package:xmu_rollcall/features/academic/academic_identity.dart';
import 'package:xmu_rollcall/features/academic/academic_session.dart';
import 'package:xmu_rollcall/features/academic/academic_student_profile_provider.dart';
import 'package:xmu_rollcall/features/auth/auth_controller.dart';
import 'package:xmu_rollcall/features/auth/auth_models.dart';
import 'package:xmu_rollcall/features/auth/auth_repository.dart';

class _Repo extends Fake implements AuthRepository {}

class _Auth extends AuthController {
  _Auth() : super(_Repo()) {
    state = const AuthState(
      status: AuthStatus.signedIn,
      profile: UserProfile(id: 7, name: 'fixture'),
    );
  }
}

class _ProfileReader extends AcademicStudentProfileReader {
  _ProfileReader({this.fail = false})
    : super(AcademicSession(store: SecureStore.memory()));
  final bool fail;
  int calls = 0;

  @override
  Future<AcademicStudentProfile> fetch(
    int uid,
    AcademicIdentity identity,
  ) async {
    calls++;
    if (fail) throw const FormatException('fixture failure');
    return const AcademicStudentProfile(
      college: '更新学院',
      major: '更新专业',
      year: 2025,
    );
  }
}

void main() {
  final now = DateTime(2026, 11, 24, 10);
  const oldProfile = AcademicStudentProfile(
    college: '缓存学院',
    major: '缓存专业',
    year: 2024,
  );
  final identity = AcademicIdentity(
    username: 'fixture',
    isCurrent: () async => true,
  );

  ProviderContainer createContainer({
    required SecureStore store,
    required _ProfileReader reader,
  }) => ProviderContainer(
    overrides: [
      secureStoreProvider.overrideWithValue(store),
      authControllerProvider.overrideWith((_) => _Auth()),
      academicIdentityResolverProvider.overrideWithValue((_) async => identity),
      academicStudentProfileReaderProvider.overrideWithValue(() => reader),
      academicStudentProfileClockProvider.overrideWithValue(() => now),
    ],
  );

  String cachedProfile({required int version, DateTime? fetchedAt}) =>
      jsonEncode({
        ...oldProfile.toJson(),
        'version': version,
        if (fetchedAt != null) 'fetchedAt': fetchedAt.toIso8601String(),
      });

  test('fresh profile cache is shown without a network read', () async {
    final store = SecureStore.memory({
      academicStudentProfileKey(7): cachedProfile(
        version: academicStudentProfileCacheVersion,
        fetchedAt: now.subtract(const Duration(days: 29)),
      ),
    });
    final reader = _ProfileReader();
    final container = createContainer(store: store, reader: reader);
    addTearDown(container.dispose);
    final provider = academicStudentProfileProvider(7);
    final subscription = container.listen(provider, (_, _) {});
    addTearDown(subscription.close);

    final value = await container.read(provider.future);
    expect(value?.major, '缓存专业');
    expect(container.read(provider.notifier).backgroundRefresh, isNull);
    expect(reader.calls, 0);
  });

  test(
    'expired profile is shown first then refreshed with a new success time',
    () async {
      final store = SecureStore.memory({
        academicStudentProfileKey(7): cachedProfile(
          version: academicStudentProfileCacheVersion,
          fetchedAt: now.subtract(const Duration(days: 30)),
        ),
      });
      final reader = _ProfileReader();
      final container = createContainer(store: store, reader: reader);
      addTearDown(container.dispose);
      final provider = academicStudentProfileProvider(7);
      final subscription = container.listen(provider, (_, _) {});
      addTearDown(subscription.close);

      final value = await container.read(provider.future);
      expect(value?.major, '缓存专业');
      await container.read(provider.notifier).backgroundRefresh;
      expect(reader.calls, 1);
      final saved =
          jsonDecode((await store.read(academicStudentProfileKey(7)))!)
              as Map<String, dynamic>;
      expect(saved['major'], '更新专业');
      expect(saved['version'], academicStudentProfileCacheVersion);
      expect(DateTime.parse(saved['fetchedAt'] as String), now);
    },
  );

  test(
    'legacy profile is displayed and upgraded after a successful read',
    () async {
      final store = SecureStore.memory({
        academicStudentProfileKey(7): jsonEncode(oldProfile.toJson()),
      });
      final reader = _ProfileReader();
      final container = createContainer(store: store, reader: reader);
      addTearDown(container.dispose);
      final provider = academicStudentProfileProvider(7);
      final subscription = container.listen(provider, (_, _) {});
      addTearDown(subscription.close);

      final value = await container.read(provider.future);
      expect(value?.major, '缓存专业');
      await container.read(provider.notifier).backgroundRefresh;
      final saved =
          jsonDecode((await store.read(academicStudentProfileKey(7)))!)
              as Map<String, dynamic>;
      expect(saved['version'], academicStudentProfileCacheVersion);
      expect(saved['fetchedAt'], now.toIso8601String());
    },
  );

  test(
    'failed refresh preserves the old cache and its successful timestamp',
    () async {
      final raw = cachedProfile(
        version: academicStudentProfileCacheVersion,
        fetchedAt: now.subtract(const Duration(days: 31)),
      );
      final store = SecureStore.memory({academicStudentProfileKey(7): raw});
      final reader = _ProfileReader(fail: true);
      final container = createContainer(store: store, reader: reader);
      addTearDown(container.dispose);
      final provider = academicStudentProfileProvider(7);
      final subscription = container.listen(provider, (_, _) {});
      addTearDown(subscription.close);

      final value = await container.read(provider.future);
      expect(value?.major, '缓存专业');
      await container.read(provider.notifier).backgroundRefresh;
      expect(await store.read(academicStudentProfileKey(7)), raw);
      expect(reader.calls, 1);
    },
  );
}
