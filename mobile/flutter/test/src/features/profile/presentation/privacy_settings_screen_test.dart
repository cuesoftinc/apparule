import 'package:apparule/src/core/data/api_errors.dart';
import 'package:apparule/src/core/ui/app_switch.dart';
import 'package:apparule/src/features/profile/data/profile_repository_fake.dart';
import 'package:apparule/src/features/profile/domain/profile.dart';
import 'package:apparule/src/features/profile/presentation/privacy_settings_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../helpers/pump_app.dart';

/// B7 Privacy & consent sub-screen (207:7155): the model-training opt-in and
/// the nearby toggle, the retention notice, the seeded consent ledger. There
/// is no AI-processing switch: the model-training switch is the only consent
/// switch, off until granted and never available to a 13 to 17 account.
void main() {
  final pinned = DateTime.utc(2026, 7, 22, 12);

  Future<ProfileRepositoryFake> pump(
    WidgetTester tester, {
    bool teen = false,
    double height = 1800,
  }) async {
    tester.view.physicalSize = Size(390, height);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final repository = ProfileRepositoryFake(now: () => pinned, teen: teen);
    await tester.pumpApp(
      const PrivacySettingsScreen(),
      profileRepository: repository,
    );
    await tester.pumpAndSettle();
    return repository;
  }

  testWidgets('renders the switches, retention copy and the consent '
      'ledger off the pinned clock', (tester) async {
    await pump(tester);

    expect(find.text('Model Training'), findsOneWidget);
    expect(find.text('Help Improve Measurements'), findsOneWidget);
    expect(find.text('Use My City for Nearby Recommendations'), findsOneWidget);
    expect(
      find.textContaining(
        'Capture photos are deleted automatically 30 '
        'days after a session is saved.',
      ),
      findsOneWidget,
    );
    // Consent seeds 40d before the pinned Jul 22 clock → Jun 12.
    expect(
      find.text('Terms of service — accepted Jun 12, 2026'),
      findsOneWidget,
    );
    expect(find.text('Privacy policy — accepted Jun 12, 2026'), findsOneWidget);
    expect(find.text('Privacy Policy'), findsOneWidget);
  });

  testWidgets('there is no AI-processing switch: four switches, no photo '
      'processing copy', (tester) async {
    await pump(tester);

    expect(find.byType(AppSwitch), findsNWidgets(4));
    expect(
      find.text('Process My Photos to Estimate Measurements'),
      findsNothing,
    );
    expect(find.text('AI Processing'), findsNothing);
    expect(find.textContaining('camera capture'), findsNothing);
  });

  testWidgets(
    'Appear on Guest Lists is on by default and saves when switched',
    (
      tester,
    ) async {
      final repository = await pump(tester);

      expect(find.text('Appear on Guest Lists'), findsOneWidget);
      expect((await repository.me())!.privacyPrefs.appearOnGuestLists, isTrue);
      final row = find.byType(AppSwitch).at(3);
      expect(tester.widget<AppSwitch>(row).value, isTrue);

      await tester.tap(row);
      await tester.pumpAndSettle();
      expect((await repository.me())!.privacyPrefs.appearOnGuestLists, isFalse);
      expect(tester.widget<AppSwitch>(row).value, isFalse);
    },
  );

  testWidgets('model training is off until switched on, then shows in the '
      'consent history, and a withdrawal says so', (tester) async {
    final repository = await pump(tester);

    expect((await repository.me())!.privacyPrefs.modelTraining, isFalse);
    expect(find.textContaining('Help Improve Measurements —'), findsNothing);
    final training = find.byType(AppSwitch).first;
    expect(tester.widget<AppSwitch>(training).value, isFalse);
    expect(tester.widget<AppSwitch>(training).onChanged, isNotNull);

    // Model training, then nearby recommendations, in that order.
    await tester.tap(training);
    await tester.pumpAndSettle();
    expect((await repository.me())!.privacyPrefs.modelTraining, isTrue);
    expect(tester.widget<AppSwitch>(training).value, isTrue);
    expect(
      find.text('Help Improve Measurements — granted Jul 22, 2026'),
      findsOneWidget,
    );

    await tester.tap(training);
    await tester.pumpAndSettle();
    expect((await repository.me())!.privacyPrefs.modelTraining, isFalse);
    expect(
      find.text('Help Improve Measurements — withdrawn Jul 22, 2026'),
      findsOneWidget,
    );
    // Latest wins: one model-training line, never a granted and a withdrawn.
    expect(find.textContaining('Help Improve Measurements —'), findsOneWidget);
  });

  testWidgets('for a 13 to 17 account model training is unavailable: off, '
      'disabled, with its reason', (tester) async {
    final repository = await pump(tester, teen: true);

    final training = tester.widget<AppSwitch>(find.byType(AppSwitch).first);
    expect(training.value, isFalse);
    expect(training.onChanged, isNull);
    expect(
      find.text(
        'Not available for ages 13 to 17. Photos from accounts under 18 are '
        'never used to train the model.',
      ),
      findsOneWidget,
    );
    expect(find.textContaining('you can withdraw at any time'), findsNothing);

    await tester.tap(find.byType(AppSwitch).first);
    await tester.pumpAndSettle();
    expect((await repository.me())!.privacyPrefs.modelTraining, isFalse);
    expect(find.textContaining('Help Improve Measurements —'), findsNothing);
    // Nearby recommendations stay a normal switch.
    expect(
      tester.widget<AppSwitch>(find.byType(AppSwitch).last).onChanged,
      isNotNull,
    );
  });

  testWidgets('the fake refuses a model-training grant from a 13 to 17 '
      'account', (tester) async {
    final repository = ProfileRepositoryFake(now: () => pinned, teen: true);
    await tester.runAsync(() async {
      await expectLater(
        repository.setPrivacyPrefs(const PrivacyPrefs(modelTraining: true)),
        throwsA(
          isA<ApiFailure>().having(
            (e) => e.code,
            'code',
            'model_training_unavailable',
          ),
        ),
      );
      expect((await repository.me())!.privacyPrefs.modelTraining, isFalse);
    });
  });
}
