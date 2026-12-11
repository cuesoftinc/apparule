import 'package:apparule/src/app/app.dart';
import 'package:apparule/src/core/data/api_errors.dart';
import 'package:apparule/src/core/ui/app_platform.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/features/auth/data/age_consent_repository.dart';
import 'package:apparule/src/features/auth/data/age_consent_repository_fake.dart';
import 'package:apparule/src/features/auth/data/auth_repository_fake.dart';
import 'package:apparule/src/features/auth/presentation/age_consent_screen.dart';
import 'package:apparule/src/features/auth/presentation/parent_consent_screen.dart';
import 'package:apparule/src/features/auth/presentation/sign_in_screen.dart';
import 'package:apparule/src/features/feed/presentation/home_screen.dart';
import 'package:apparule/src/features/profile/presentation/body_choice_screen.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../helpers/boot_app.dart';
import '../../../../helpers/notched.dart';
import '../../../../helpers/pump_app.dart';
import '../../../adaptive/adaptive_helpers.dart';

bool _enabled(WidgetTester tester) =>
    tester.widget<Button>(find.byType(Button)).onPressed != null;

/// The phone flow: the step's whole form is on screen without scrolling
/// (the iPad layouts are covered by the whole-screen lock test).
Future<void> _bootToAge(WidgetTester tester) async {
  useWindow(tester, const Size(390, 844));
  await pumpBootedApp(
    tester,
    reducedMotion: true,
    authRepository: AuthRepositoryFake(
      initialSession: AuthRepositoryFake.seedSession,
    ),
  );
  routerOf(tester).go(const AgeConsentRoute().location);
  await tester.pumpAndSettle();
}

AgeConsentRepositoryFake _repositoryOf(WidgetTester tester) =>
    ProviderScope.containerOf(
          tester.element(find.byType(ApparuleApp)),
        ).read(ageConsentRepositoryProvider)
        as AgeConsentRepositoryFake;

void main() {
  for (final platform in AppPlatform.values) {
    for (final mode in <ThemeMode>[ThemeMode.light, ThemeMode.dark]) {
      testWidgets('Age and Parent Consent renders the Figma copy '
          '(${platform.name} ${mode.name})', (tester) async {
        await tester.pumpApp(
          reducedMotion: true,
          AgeConsentScreen(platform: platform),
          themeMode: mode,
        );

        expect(find.text('Your Age'), findsOneWidget);
        expect(find.text('How Old Are You?'), findsOneWidget);
        expect(
          find.text(
            'Apparule is for people 13 and over. Under 18s need a parent or '
            'guardian to agree.',
          ),
          findsOneWidget,
        );
        expect(find.text('I am 18 or older'), findsOneWidget);
        expect(
          find.text('You agree to the terms for yourself.'),
          findsOneWidget,
        );
        expect(find.text('I am 13 to 17'), findsOneWidget);
        expect(
          find.text(
            'A parent or guardian must agree before you can use Apparule.',
          ),
          findsOneWidget,
        );
        expect(find.text('Continue'), findsOneWidget);
        expect(_enabled(tester), isFalse);
        expect(find.byType(TextField), findsNothing);
        expect(tester.takeException(), isNull);
      });

      testWidgets('choosing 13 to 17 reveals the parent fields '
          '(${platform.name} ${mode.name})', (tester) async {
        await tester.pumpApp(
          reducedMotion: true,
          AgeConsentScreen(platform: platform),
          themeMode: mode,
        );

        await tester.tap(find.text('I am 13 to 17'));
        await tester.pump();

        expect(find.text('Parent or Guardian Email'), findsOneWidget);
        expect(find.text('parent@example.com'), findsOneWidget);
        expect(
          find.text('We will email them a link to approve you.'),
          findsOneWidget,
        );
        expect(find.text('I have asked my parent or guardian'), findsOneWidget);
        expect(find.text('Send Consent Request'), findsOneWidget);
        expect(_enabled(tester), isFalse);
        expect(tester.takeException(), isNull);
      });
    }
  }

  testWidgets('18 or older enables Continue and goes on to the body step, '
      'which Skip leaves for the feed', (tester) async {
    await _bootToAge(tester);

    await tester.tap(find.text('I am 18 or older'));
    await tester.pump();
    expect(_enabled(tester), isTrue);
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();

    expect(find.byType(BodyChoiceScreen), findsOneWidget);
    expect(find.byType(HomeScreen), findsNothing);
    await tester.tap(find.text('Skip'));
    await tester.pumpAndSettle();
    expect(find.byType(HomeScreen), findsOneWidget);
    expect(_repositoryOf(tester).parentRequests, isEmpty);
    expect(await _repositoryOf(tester).isDone(), isTrue);
  });

  testWidgets('13 to 17 needs the address and the tick before it sends', (
    tester,
  ) async {
    await _bootToAge(tester);

    await tester.tap(find.text('I am 13 to 17'));
    await tester.pump();
    expect(_enabled(tester), isFalse);

    await tester.enterText(find.byType(TextField), 'parent@example.com');
    await tester.pump();
    expect(_enabled(tester), isFalse);

    await tester.tap(find.text('I have asked my parent or guardian'));
    await tester.pump();
    expect(_enabled(tester), isTrue);

    await tester.tap(find.text('Send Consent Request'));
    await tester.pumpAndSettle();

    // Held until a parent approves: the Parent Approval screen, not the app.
    expect(find.byType(ParentConsentScreen), findsOneWidget);
    expect(find.byType(HomeScreen), findsNothing);
    expect(_repositoryOf(tester).parentRequests, <String>[
      'parent@example.com',
    ]);
  });

  testWidgets('a malformed parent address is refused before any request', (
    tester,
  ) async {
    await _bootToAge(tester);

    await tester.tap(find.text('I am 13 to 17'));
    await tester.pump();
    await tester.enterText(find.byType(TextField), 'parent');
    await tester.tap(find.text('I have asked my parent or guardian'));
    await tester.pump();
    await tester.tap(find.text('Send Consent Request'));
    await tester.pump();

    expect(find.text('Enter a valid email address.'), findsOneWidget);
    expect(find.byType(AgeConsentScreen), findsOneWidget);
    expect(_repositoryOf(tester).parentRequests, isEmpty);
  });

  testWidgets("the account's own address is refused on the field", (
    tester,
  ) async {
    await _bootToAge(tester);
    _repositoryOf(tester).refuseWith = ApiFailure(
      'own',
      status: 422,
      code: 'parent_email_own',
    );

    await tester.tap(find.text('I am 13 to 17'));
    await tester.pump();
    await tester.enterText(find.byType(TextField), 'me@example.com');
    await tester.tap(find.text('I have asked my parent or guardian'));
    await tester.pump();
    await tester.tap(find.text('Send Consent Request'));
    await tester.pumpAndSettle();

    expect(
      find.text('Use your parent or guardian’s email, not your own.'),
      findsOneWidget,
    );
    expect(
      find.text('Something went wrong signing you in. Try again.'),
      findsNothing,
    );
    expect(find.byType(AgeConsentScreen), findsOneWidget);
    expect(_repositoryOf(tester).parentRequests, isEmpty);
  });

  testWidgets('switching back to 18 or older hides the parent fields', (
    tester,
  ) async {
    await tester.pumpApp(reducedMotion: true, const AgeConsentScreen());

    await tester.tap(find.text('I am 13 to 17'));
    await tester.pump();
    await tester.tap(find.text('I am 18 or older'));
    await tester.pump();

    expect(find.byType(TextField), findsNothing);
    expect(find.text('Continue'), findsOneWidget);
    expect(_enabled(tester), isTrue);
  });

  testWidgets('Back signs out and returns to the Welcome screen', (
    tester,
  ) async {
    await _bootToAge(tester);

    final semantics = tester.ensureSemantics();
    await tester.pump();
    await tester.tap(find.bySemanticsLabel('Back'));
    await tester.pumpAndSettle();

    expect(find.byType(SignInScreen), findsOneWidget);
    expect(find.byType(AgeConsentScreen), findsNothing);
    semantics.dispose();
  });

  testWidgets('keeps content clear of notch and status-bar top insets', (
    tester,
  ) async {
    applyNotchedView(tester);
    await tester.pumpApp(reducedMotion: true, const AgeConsentScreen());
    await expectContentClearOfTopInsets(tester);
  });
}
