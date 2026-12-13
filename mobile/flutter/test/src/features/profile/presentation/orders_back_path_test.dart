import 'dart:ui' show Size;

import 'package:apparule/src/features/auth/data/auth_repository_fake.dart';
import 'package:apparule/src/features/earnings/presentation/designer_onboarding_screen.dart';
import 'package:apparule/src/features/orders/presentation/orders_screen.dart';
import 'package:apparule/src/features/profile/presentation/profile_parts.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../../helpers/boot_app.dart';
import '../../../../helpers/in_memory_persistence.dart';

void main() {
  Future<void> bootProfile(WidgetTester tester) async {
    tester.view
      ..physicalSize = const Size(412, 915)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await pumpBootedApp(
      tester,
      reducedMotion: true,
      persistenceService: InMemoryPersistenceService()
        ..sessionToken = AuthRepositoryFake.fakeSessionToken,
    );
    routerOf(tester).go('/profile');
    await tester.pumpAndSettle();
  }

  testWidgets('Orders from the profile menu can go back', (tester) async {
    await bootProfile(tester);
    await tester.tap(find.byType(ProfileMoreButton));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Orders').last);
    await tester.pumpAndSettle();

    final router = routerOf(tester);
    expect(find.byType(OrdersScreen), findsOneWidget);
    expect(router.canPop(), isTrue);
  });

  testWidgets('Orders from the You shortcuts can go back', (tester) async {
    await bootProfile(tester);
    await tester.tap(find.text('Orders').first);
    await tester.pumpAndSettle();

    final router = routerOf(tester);
    expect(find.byType(OrdersScreen), findsOneWidget);
    expect(router.canPop(), isTrue);
  });

  testWidgets('designer onboarding from the Studio can go back', (
    tester,
  ) async {
    await bootProfile(tester);
    routerOf(tester).go('/studio');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Become a Designer'));
    await tester.pumpAndSettle();

    expect(find.byType(DesignerOnboardingScreen), findsOneWidget);
    expect(routerOf(tester).canPop(), isTrue);
  });
}
