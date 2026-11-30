import 'package:cookie_jar/cookie_jar.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:xmu_rollcall/app/academic_initialization.dart';
import 'package:xmu_rollcall/app/providers.dart';
import 'package:xmu_rollcall/features/auth/auth_controller.dart';
import 'package:xmu_rollcall/features/auth/auth_models.dart';
import 'package:xmu_rollcall/features/monitor/monitor_controller.dart';

AuthController createAppAuthController(Ref ref) {
  final container = ref.container;
  return AuthController(
    ref.watch(authRepositoryProvider),
    afterRestore: (profile) => _initializeAcademicData(container, profile),
    afterSignIn: (profile, username, password) => _initializeAcademicData(
      container,
      profile,
      username: username,
      password: password,
      sso: container.read(tronHttpClientProvider).cookieJar,
    ),
    beforeSignOut: () => ref
        .read(monitorControllerProvider.notifier)
        .stopAllAsync(reason: 'sign_out'),
  );
}

Future<void> _initializeAcademicData(
  ProviderContainer container,
  UserProfile profile, {
  CookieJar? sso,
  String? username,
  String? password,
}) => container
    .read(academicInitializationProvider)
    .initializeOwner(
      ownerId: profile.id,
      sso: sso,
      username: username,
      password: password,
    );
