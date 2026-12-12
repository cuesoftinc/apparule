import 'package:apparule/src/app/di.dart';
import 'package:apparule/src/features/auth/data/auth_repository.dart';
import 'package:apparule/src/features/auth/data/auth_repository_fake.dart';
import 'package:apparule/src/features/profile/data/profile_repository_fake.dart';
import 'package:apparule/src/features/profile/domain/profile.dart';
import 'package:apparule/src/features/profile/presentation/settings_view_model.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../../helpers/in_memory_persistence.dart';

DateTime _now() => DateTime.utc(2026, 12, 12);

class _RefusedDeletion extends ProfileRepositoryFake {
  _RefusedDeletion() : super(viewer: 'temi.adeyemi', now: _now);

  @override
  Future<Profile> requestDeletion() async => throw StateError('open orders');
}

ProviderContainer _signedIn(ProfileRepositoryFake profiles) {
  final container = ProviderContainer(
    overrides: [
      ...fakeRepositoryOverrides(
        persistenceService: InMemoryPersistenceService(),
        profileRepository: profiles,
        authRepository: AuthRepositoryFake(
          initialSession: AuthRepositoryFake.seedSession,
        ),
      ),
    ],
  );
  addTearDown(container.dispose);
  return container;
}

/// Delete Account says "You will be signed out everywhere": once the API
/// accepts the request the app is signed out too and lands on sign-in; a
/// refused request leaves the session alone.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('an accepted deletion signs the app out', () async {
    final container = _signedIn(
      ProfileRepositoryFake(viewer: 'temi.adeyemi', now: _now),
    );
    final session = container.listen(authSessionProvider, (_, _) {});
    addTearDown(session.close);
    await container.read(authSessionProvider.future);
    expect(container.read(authSessionProvider).value, isNotNull);
    await container.read(settingsViewModelProvider.future);

    await container.read(settingsViewModelProvider.notifier).requestDeletion();
    await Future<void>.delayed(Duration.zero);

    expect(container.read(authSessionProvider).value, isNull);
  });

  test('a refused deletion keeps the session', () async {
    final container = _signedIn(_RefusedDeletion());
    final session = container.listen(authSessionProvider, (_, _) {});
    addTearDown(session.close);
    await container.read(authSessionProvider.future);
    await container.read(settingsViewModelProvider.future);

    await expectLater(
      container.read(settingsViewModelProvider.notifier).requestDeletion(),
      throwsStateError,
    );
    await Future<void>.delayed(Duration.zero);

    expect(container.read(authSessionProvider).value, isNotNull);
  });
}
