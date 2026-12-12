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
import 'package:shared_preferences/shared_preferences.dart';

import '../../../../helpers/boot_app.dart';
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
      testWidgets('choosing 13 to 17 reveals the parent fields '
          '(${platform.name} ${mode.name})', (tester) async {
        await tester.pumpApp(
          reducedMotion: true,
          AgeConsentScreen(platform: platform),
          themeMode: mode,
        );

        await tester.tap(find.text('I am 13 to 17'));
        await tester.pump();

        expect(find.text('Parent or Guardian Name'), findsOneWidget);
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

  testWidgets('13 to 17 needs the name, the address and the tick before it '
      'sends', (tester) async {
    await _bootToAge(tester);

    await tester.tap(find.text('I am 13 to 17'));
    await tester.pump();
    expect(_enabled(tester), isFalse);

    await tester.enterText(find.byType(TextField).last, 'parent@example.com');
    await tester.pump();
    expect(_enabled(tester), isFalse);

    // The name alone is not enough either: a one-character name is refused
    // on the field and keeps the button off.
    await tester.enterText(find.byType(TextField).first, 'A');
    await tester.tap(find.text('I have asked my parent or guardian'));
    await tester.pump();
    expect(find.text('Enter at least 2 characters.'), findsOneWidget);
    expect(_enabled(tester), isFalse);

    await tester.enterText(find.byType(TextField).first, '  Ada Parent  ');
    await tester.pump();
    expect(find.text('Enter at least 2 characters.'), findsNothing);
    expect(_enabled(tester), isTrue);

    // Unticking holds the button off again; the tick is put back.
    await tester.tap(find.text('I have asked my parent or guardian'));
    await tester.pump();
    expect(_enabled(tester), isFalse);

    await tester.tap(find.text('I have asked my parent or guardian'));
    await tester.pump();
    expect(_enabled(tester), isTrue);

    await tester.ensureVisible(find.text('Send Consent Request'));
    await tester.tap(find.text('Send Consent Request'));
    await tester.pumpAndSettle();

    // Held until a parent approves: the Parent Approval screen, not the app.
    expect(find.byType(ParentConsentScreen), findsOneWidget);
    expect(find.byType(HomeScreen), findsNothing);
    expect(_repositoryOf(tester).parentRequests, <String>[
      'parent@example.com',
    ]);
    expect(_repositoryOf(tester).parentNames, <String>['Ada Parent']);
  });

  testWidgets('a malformed parent address is refused before any request', (
    tester,
  ) async {
    await _bootToAge(tester);

    await tester.tap(find.text('I am 13 to 17'));
    await tester.pump();
    await tester.enterText(find.byType(TextField).first, 'Ada Parent');
    await tester.enterText(find.byType(TextField).last, 'parent');
    await tester.tap(find.text('I have asked my parent or guardian'));
    await tester.pump();
    await tester.ensureVisible(find.text('Send Consent Request'));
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
    await tester.enterText(find.byType(TextField).first, 'Ada Parent');
    await tester.enterText(find.byType(TextField).last, 'me@example.com');
    await tester.tap(find.text('I have asked my parent or guardian'));
    await tester.pump();
    await tester.ensureVisible(find.text('Send Consent Request'));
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

  testWidgets('under 13 is refused: a plain refusal with Sign Out, and nothing '
      'is stored', (tester) async {
    await _bootToAge(tester);

    expect(find.text('I am under 13'), findsOneWidget);
    final keysBefore = (await SharedPreferences.getInstance()).getKeys();
    await tester.tap(find.text('I am under 13'));
    await tester.pump();
    expect(find.byType(TextField), findsNothing);
    expect(_enabled(tester), isTrue);
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();

    expect(find.text('Apparule Is for 13 and Over'), findsOneWidget);
    expect(
      find.text(
        'We can’t create an account for you yet, and nothing you entered was '
        'saved. You are welcome to come back once you are 13.',
      ),
      findsOneWidget,
    );
    expect(find.text('Sign Out'), findsOneWidget);
    expect(find.text('Continue'), findsNothing);
    final repository = _repositoryOf(tester);
    expect(repository.under13Refusals, 1);
    expect(repository.parentRequests, isEmpty);
    expect(await repository.parentConsent(), isNull);
    // Nothing is kept on the device.
    expect((await SharedPreferences.getInstance()).getKeys(), keysBefore);

    await tester.tap(find.text('Sign Out'));
    await tester.pumpAndSettle();
    expect(find.byType(SignInScreen), findsOneWidget);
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
}
