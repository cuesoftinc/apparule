import 'package:apparule/src/features/auth/data/auth_repository_fake.dart';
import 'package:apparule/src/features/profile/data/profile_repository_fake.dart';
import 'package:apparule/src/features/profile/presentation/appearance_screen.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../../helpers/boot_app.dart';
import '../../../../helpers/in_memory_persistence.dart';

void main() {
  testWidgets('picking a language in Settings saves it on the account too', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 1800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final profiles = ProfileRepositoryFake(now: () => DateTime(2026, 12, 10));
    await pumpBootedApp(
      tester,
      reducedMotion: true,
      profileRepository: profiles,
      persistenceService: InMemoryPersistenceService()
        ..sessionToken = AuthRepositoryFake.fakeSessionToken,
    );
    routerOf(tester).go(const AppearanceRoute().location);
    await tester.pumpAndSettle();
    expect(find.byType(AppearanceScreen), findsOneWidget);
    expect(profiles.language, isNull);

    await tester.tap(find.text('Français'));
    await tester.pumpAndSettle();
    expect(profiles.language, 'fr');

    await tester.tap(find.text('العربية'));
    await tester.pumpAndSettle();
    expect(profiles.language, 'ar');
  });

  testWidgets('going back to the device language saves the language the '
      'device resolves to', (tester) async {
    tester.view.physicalSize = const Size(390, 1800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final profiles = ProfileRepositoryFake(now: () => DateTime(2026, 12, 10));
    await pumpBootedApp(
      tester,
      reducedMotion: true,
      profileRepository: profiles,
      persistenceService: InMemoryPersistenceService()
        ..sessionToken = AuthRepositoryFake.fakeSessionToken,
    );
    routerOf(tester).go(const AppearanceRoute().location);
    await tester.pumpAndSettle();

    await tester.tap(find.text('Português'));
    await tester.pumpAndSettle();
    expect(profiles.language, 'pt');

    await tester.tap(find.text('Idioma do dispositivo'));
    await tester.pumpAndSettle();
    // The test device speaks English.
    expect(profiles.language, 'en');
  });
}
