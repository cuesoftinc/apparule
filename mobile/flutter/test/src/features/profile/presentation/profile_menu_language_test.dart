import 'dart:async';

import 'package:apparule/src/app/app.dart';
import 'package:apparule/src/core/l10n/locale_controller.dart';
import 'package:apparule/src/features/auth/data/auth_repository_fake.dart';
import 'package:apparule/src/features/profile/presentation/profile_parts.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../../helpers/boot_app.dart';
import '../../../../helpers/in_memory_persistence.dart';

void main() {
  testWidgets('the profile menu names Orders in the chosen language', (
    tester,
  ) async {
    await pumpBootedApp(
      tester,
      reducedMotion: true,
      persistenceService: InMemoryPersistenceService()
        ..sessionToken = AuthRepositoryFake.fakeSessionToken,
    );
    unawaited(
      ProviderScope.containerOf(
        tester.element(find.byType(ApparuleApp)),
      ).read(localeControllerProvider.notifier).set('ar'),
    );
    await tester.pumpAndSettle();
    routerOf(tester).go('/profile');
    await tester.pumpAndSettle();
    await tester.tap(find.byType(ProfileMoreButton));
    await tester.pumpAndSettle();

    expect(find.text('Orders'), findsNothing);
    expect(find.text('الطلبات'), findsWidgets);
  });
}
