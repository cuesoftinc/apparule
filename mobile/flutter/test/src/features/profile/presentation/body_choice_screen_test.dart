import 'package:apparule/src/app/app.dart';
import 'package:apparule/src/core/ui/app_platform.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/features/auth/data/auth_repository_fake.dart';
import 'package:apparule/src/features/feed/presentation/home_screen.dart';
import 'package:apparule/src/features/profile/data/profile_repository.dart';
import 'package:apparule/src/features/profile/data/profile_repository_fake.dart';
import 'package:apparule/src/features/profile/domain/body_choice.dart';
import 'package:apparule/src/features/profile/presentation/body_choice_screen.dart';
import 'package:apparule/src/features/profile/presentation/body_silhouette.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../helpers/boot_app.dart';
import '../../../../helpers/pump_app.dart';
import '../../../adaptive/adaptive_helpers.dart';

Button _button(WidgetTester tester, String label) =>
    tester.widget<Button>(find.widgetWithText(Button, label));

Future<void> _bootToBodyStep(WidgetTester tester) async {
  useWindow(tester, const Size(390, 844));
  await pumpBootedApp(
    tester,
    reducedMotion: true,
    authRepository: AuthRepositoryFake(
      initialSession: AuthRepositoryFake.seedSession,
    ),
  );
  routerOf(tester).go(const BodyChoiceRoute().location);
  await tester.pumpAndSettle();
}

ProviderContainer _container(WidgetTester tester) =>
    ProviderScope.containerOf(tester.element(find.byType(ApparuleApp)));

/// The step after the age step (R118): Woman, Man or the Unisex body, optional.
void main() {
  for (final platform in AppPlatform.values) {
    for (final mode in <ThemeMode>[ThemeMode.light, ThemeMode.dark]) {
      testWidgets('asks which body to show with three choices and a silhouette '
          'each (${platform.name} ${mode.name})', (tester) async {
        await tester.pumpApp(
          reducedMotion: true,
          BodyChoiceScreen(platform: platform),
          themeMode: mode,
        );

        expect(find.text('Your Body'), findsOneWidget);
        expect(find.text('Which Body Should We Show You?'), findsOneWidget);
        expect(find.text('Woman'), findsOneWidget);
        expect(find.text('Man'), findsOneWidget);
        expect(find.text('Unisex Body'), findsOneWidget);
        expect(find.byType(BodySilhouette), findsNWidgets(3));
        expect(
          <BodyChoice>[
            for (final s in tester.widgetList<BodySilhouette>(
              find.byType(BodySilhouette),
            ))
              s.choice,
          ],
          BodyChoice.values,
        );
        // Nothing is chosen yet: Continue waits, Skip is open.
        expect(_button(tester, 'Continue').onPressed, isNull);
        expect(_button(tester, 'Skip').onPressed, isNotNull);
        expect(tester.takeException(), isNull);
      });
    }
  }

  testWidgets('Continue saves the chosen body on the account and lands on the '
      'feed', (tester) async {
    await _bootToBodyStep(tester);
    expect(find.byType(BodyChoiceScreen), findsOneWidget);

    await tester.tap(find.text('Man'));
    await tester.pump();
    expect(_button(tester, 'Continue').onPressed, isNotNull);
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();

    expect(find.byType(HomeScreen), findsOneWidget);
    final me = await _container(tester).read(profileRepositoryProvider).me();
    expect(me?.bodyChoice, BodyChoice.men);
  });

  testWidgets('Skip records the skip and chooses no body, so the first '
      'portrait asks', (tester) async {
    await _bootToBodyStep(tester);
    final profiles =
        _container(tester).read(profileRepositoryProvider)
            as ProfileRepositoryFake;
    final before = (await profiles.me())?.bodyChoice;

    await tester.tap(find.text('Skip'));
    await tester.pumpAndSettle();

    expect(find.byType(HomeScreen), findsOneWidget);
    expect(profiles.bodyStepSkipped, isTrue);
    expect((await profiles.me())?.bodyChoice, before);
  });
}
