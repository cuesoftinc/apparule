import 'package:apparule/src/app/app.dart';
import 'package:apparule/src/core/ui/adaptive/adaptive_spec.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/core/ui/side_rail.dart';
import 'package:apparule/src/features/auth/data/age_consent_repository.dart';
import 'package:apparule/src/features/auth/data/age_consent_repository_fake.dart';
import 'package:apparule/src/features/auth/data/auth_repository_fake.dart';
import 'package:apparule/src/features/auth/data/parent_consent_status.dart';
import 'package:apparule/src/features/auth/presentation/first_action_screen.dart';
import 'package:apparule/src/features/auth/presentation/parent_consent_screen.dart';
import 'package:apparule/src/features/feed/presentation/home_screen.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/boot_app.dart';

/// The owner's copy says "A parent or guardian must agree before you can use
/// Apparule.", so a 13 to 17 account no parent has approved (waiting,
/// declined or expired) sees only its Parent Approval screen: every route
/// sends it there, and an approval lets it into the app.
void main() {
  ProviderContainer containerOf(WidgetTester tester) =>
      ProviderScope.containerOf(tester.element(find.byType(ApparuleApp)));

  Future<AgeConsentRepositoryFake> answerAsTeen(WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await pumpBootedApp(
      tester,
      reducedMotion: true,
      authRepository: AuthRepositoryFake(
        initialSession: AuthRepositoryFake.seedSession,
      ),
    );
    routerOf(tester).go(const AgeConsentRoute().location);
    await tester.pumpAndSettle();
    await tester.tap(find.text('I am 13 to 17'));
    await tester.pump();
    await tester.enterText(find.byType(TextField), 'mum@example.com');
    await tester.pump();
    await tester.tap(find.text('I have asked my parent or guardian'));
    await tester.pump();
    await tester.tap(find.text('Send Consent Request'));
    await tester.pumpAndSettle();
    return containerOf(tester).read(ageConsentRepositoryProvider)
        as AgeConsentRepositoryFake;
  }

  testWidgets('a teen who asked a parent lands on the hold, not the app', (
    tester,
  ) async {
    await answerAsTeen(tester);

    expect(find.byType(ParentConsentScreen), findsOneWidget);
    expect(find.byType(FirstActionScreen), findsNothing);
    expect(find.text('Log Out'), findsOneWidget);
    expect(find.text('Delete Account'), findsOneWidget);
    expect(find.text('Contact Support'), findsOneWidget);
    expect(find.bySemanticsLabel('Back'), findsNothing);
  });

  testWidgets('every route sends a held teen back to the hold', (tester) async {
    await answerAsTeen(tester);
    final router = routerOf(tester);
    for (final location in <String>[
      const HomeRoute().location,
      const ExploreRoute().location,
      const SettingsRoute().location,
      const ParentApprovalRoute().location,
      const NotificationsRoute().location,
      const ComposerRoute().location,
    ]) {
      router.go(location);
      await tester.pumpAndSettle();
      expect(
        find.byType(ParentConsentScreen),
        findsOneWidget,
        reason: '$location must stay on the hold',
      );
      expect(find.byType(HomeScreen), findsNothing, reason: location);
    }
  });

  for (final declined in <bool>[false, true]) {
    testWidgets(
      'a ${declined ? 'declined' : 'waiting'} teen is held until a parent '
      'approves',
      (tester) async {
        final repository = await answerAsTeen(tester);
        if (declined) {
          repository.approve(declined: true);
          containerOf(tester).invalidate(parentConsentStatusProvider);
          await tester.pumpAndSettle();
          expect(find.byType(ParentConsentScreen), findsOneWidget);
        }
        repository.approve();
        containerOf(tester).invalidate(parentConsentStatusProvider);
        await tester.pumpAndSettle();

        expect(find.byType(ParentConsentScreen), findsNothing);
      },
    );
  }

  // A held account has no way into the app, so its screen shows no rail on
  // an iPad, as the age step does (the web hold is the same frame).
  for (final size in <Size>[const Size(744, 1133), const Size(1194, 834)]) {
    testWidgets('the hold shows no rail at ${size.width.toInt()}', (
      tester,
    ) async {
      await answerAsTeen(tester);
      tester.view.physicalSize = size;
      await tester.pumpAndSettle();

      expect(find.byType(ParentConsentScreen), findsOneWidget);
      expect(find.byType(AppSideRail), findsNothing);
      expect(
        adaptiveSpecFor(
          const ParentHoldRoute().location,
          WindowClass.of(size),
        ).rail,
        isFalse,
      );
    });
  }
}
