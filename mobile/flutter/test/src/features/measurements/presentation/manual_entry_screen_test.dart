import 'package:apparule/src/core/ui/manual_measure_row.dart';
import 'package:apparule/src/core/ui/weight_field.dart';
import 'package:apparule/src/features/auth/data/auth_repository_fake.dart';
import 'package:apparule/src/features/measurements/data/measurement_repository.dart';
import 'package:apparule/src/features/measurements/data/measurement_repository_fake.dart';
import 'package:apparule/src/features/measurements/presentation/manual_entry_view_model.dart';
import 'package:apparule/src/features/measurements/presentation/vault_screen.dart';
import 'package:apparule/src/features/profile/data/profile_repository_fake.dart';
import 'package:apparule/src/features/profile/domain/profile.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show TextField;

import '../../../../helpers/boot_app.dart';
import '../../../../helpers/height_boxes.dart';

/// MI-13 manual entry: the A-10 tailor templates select the field set
/// (seeded profile = women; a null template interposes the one-time
/// chooser), advisory ranges (never a hard block), save gated only on
/// having a value, saved sessions land in the vault as `method: manual`.
void main() {
  Future<void> bootToManualEntry(
    WidgetTester tester, {
    ProfileRepositoryFake? profileRepository,
    MeasurementRepository? measurementRepository,
    Size size = const Size(390, 1200),
  }) async {
    // A tall phone: the template rows + the save CTA overflow a short
    // viewport (the ListView virtualizes the CTA); a wider window takes the
    // iPad columns.
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await pumpBootedApp(
      tester,
      reducedMotion: true,
      authRepository: AuthRepositoryFake(
        initialSession: AuthRepositoryFake.seedSession,
      ),
      profileRepository: profileRepository,
      measurementRepository: measurementRepository,
    );
    routerOf(tester).go(const ManualEntryRoute().location);
    await tester.pumpAndSettle();
  }

  Future<void> scrollToSave(WidgetTester tester) async {
    await tester.scrollUntilVisible(
      find.text('Save to Vault'),
      120,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(find.text('Save to Vault'));
    await tester.pump();
  }

  testWidgets('renders the seeded women template and disables save until '
      'a value exists', (tester) async {
    await bootToManualEntry(tester);

    // Top of the A-10 women template (flows/vault.md §2) — sentence-case
    // labels; the legacy v1 vocabulary is gone from the sheet.
    for (final label in <String>['Shoulder', 'Bust', 'Under bust']) {
      expect(find.text(label), findsOneWidget);
    }
    expect(find.text('Shoulder width'), findsNothing);
    expect(find.text('Chest girth'), findsNothing);

    // Every women row exists in the virtualized list (18 measures).
    expect(kManualTemplates[MeasurementTemplate.women], hasLength(18));

    // No value yet → the save CTA is the disabled Button state.
    await scrollToSave(tester);
    await tester.tap(find.text('Save to Vault'));
    await tester.pumpAndSettle();
    expect(find.byType(VaultScreen), findsNothing);
  });

  testWidgets('saving a value creates a manual vault session', (tester) async {
    await bootToManualEntry(tester);

    // Entry is inches by default (A-9): 21 in stores 53.3 canonical cm.
    await tester.enterText(find.bySemanticsLabel('Shoulder value'), '21');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();

    await scrollToSave(tester);
    await tester.tap(find.text('Save to Vault'));
    await tester.pumpAndSettle();

    expect(find.byType(VaultScreen), findsOneWidget);
    // The shoulder row re-derives to the just-saved manual value, and the
    // History sheet lists the manual session first.
    expect(find.text('Measured Today'), findsOneWidget);
    expect(find.text('21.0 in'), findsOneWidget);
    await tester.tap(find.text('History'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Manual Entry'), findsWidgets);
  });

  testWidgets('save waits for a height; the height and weight ride the '
      'session (R130)', (tester) async {
    // An empty vault: nothing to prefill the height from.
    final repo = MeasurementRepositoryFake(bundle: _EmptyAssetBundle());
    await bootToManualEntry(tester, measurementRepository: repo);

    await tester.enterText(find.bySemanticsLabel('Shoulder value'), '21');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();

    // A value alone is not enough: the save stays shut without a height.
    await scrollToSave(tester);
    await tester.tap(find.text('Save to Vault'));
    await tester.pumpAndSettle();
    expect(find.byType(VaultScreen), findsNothing);
    expect(await repo.vaultSessions(), isEmpty);

    // Entry is feet and inches by default; weight follows in pounds.
    await tester.scrollUntilVisible(
      heightBox('Height, feet'),
      -120,
      scrollable: find.byType(Scrollable).first,
    );
    await enterHeight(tester, feet: '5', inches: '8');
    await tester.enterText(weightBox(), '150');
    await tester.pump();

    await scrollToSave(tester);
    await tester.tap(find.text('Save to Vault'));
    await tester.pumpAndSettle();

    expect(find.byType(VaultScreen), findsOneWidget);
    final saved = (await repo.vaultSessions()).first;
    expect(saved.isManual, isTrue);
    expect(saved.inputHeightCm, 172.7);
    expect(saved.inputWeightKg, 68.0);
  });

  testWidgets('the weight is optional; the height alone saves', (
    tester,
  ) async {
    final repo = MeasurementRepositoryFake(bundle: _EmptyAssetBundle());
    await bootToManualEntry(tester, measurementRepository: repo);

    await tester.enterText(find.bySemanticsLabel('Shoulder value'), '21');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await enterHeight(tester, feet: '5', inches: '8');

    await scrollToSave(tester);
    await tester.tap(find.text('Save to Vault'));
    await tester.pumpAndSettle();

    final saved = (await repo.vaultSessions()).first;
    expect(saved.inputHeightCm, 172.7);
    expect(saved.inputWeightKg, isNull);
  });

  testWidgets('the height starts from the last one in the vault', (
    tester,
  ) async {
    final repo = MeasurementRepositoryFake();
    await bootToManualEntry(tester, measurementRepository: repo);

    final last = await repo.lastInputHeightCm();
    expect(last, isNotNull);
    expect(heightBoxText(tester, 'Height, feet'), isNotEmpty);
  });

  testWidgets('out-of-range values prompt a double-check, never a block', (
    tester,
  ) async {
    await bootToManualEntry(tester);

    // 90 in = 228.6 cm — outside the canonical 30–60 cm shoulder
    // advisory; the copy renders the range in the active display unit
    // at one decimal (web/canvas parity).
    await tester.enterText(find.bySemanticsLabel('Shoulder value'), '90');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();

    expect(
      find.text('Double-check this one — outside the usual 11.8–23.6 in.'),
      findsOneWidget,
    );

    // Advisory only: the save still goes through (bodies vary).
    await scrollToSave(tester);
    await tester.tap(find.text('Save to Vault'));
    await tester.pumpAndSettle();
    expect(find.byType(VaultScreen), findsOneWidget);
    expect(find.text('90.0 in'), findsOneWidget);
  });

  testWidgets('a profile without a template gets the one-time chooser; '
      'the pick persists and swaps the rows in', (tester) async {
    final profileRepository = _NoTemplateProfileFake();
    await bootToManualEntry(tester, profileRepository: profileRepository);

    // Chooser replaces the rows — no measure inputs, no save CTA yet.
    expect(find.text('Save to Vault'), findsNothing);
    expect(find.text('Shoulder'), findsNothing);

    await tester.tap(find.text('Men’s Measurements'));
    await tester.pumpAndSettle();

    // The men template renders in place (14 measures; neck is men-only).
    expect(find.text('Shoulder'), findsOneWidget);
    expect(find.text('Chest'), findsOneWidget);
    expect(find.text('Bust'), findsNothing);
    expect(kManualTemplates[MeasurementTemplate.men], hasLength(14));

    // Persisted (the PATCH /me analogue): the profile now carries it.
    final me = await profileRepository.me();
    expect(me?.measurementTemplate, MeasurementTemplate.men);
  });

  testWidgets('an iPad lays the rows in columns, the actions at the end', (
    tester,
  ) async {
    await bootToManualEntry(tester, size: const Size(1366, 1400));
    // The height and weight lead the rows; the measures follow in columns.
    final bust = tester.getRect(find.byType(ManualMeasureRow).at(1));
    final underBust = tester.getRect(find.byType(ManualMeasureRow).at(2));
    expect(underBust.top, closeTo(bust.top, 1), reason: 'side by side');
    expect(bust.width, lessThan(600));
    final save = tester.getRect(find.text('Save to Vault'));
    expect(save.right, greaterThan(1366 / 2), reason: 'at the end');
    expect(tester.takeException(), isNull);
  });
}

/// The weight box of the form.
Finder weightBox() => find.descendant(
  of: find.byType(WeightField),
  matching: find.byType(TextField),
);

/// The seeded profile minus its template — reaches the A-10 chooser
/// (assets/seed/dev/me.json carries `"measurement_template": "women"`).
class _NoTemplateProfileFake extends ProfileRepositoryFake {
  MeasurementTemplate? _template;

  @override
  Future<Profile?> me() async {
    final me = await super.me();
    return me?.copyWith(measurementTemplate: _template);
  }

  @override
  Future<Profile> setMeasurementTemplate(MeasurementTemplate template) async {
    _template = template;
    return (await me())!;
  }
}

class _EmptyAssetBundle extends CachingAssetBundle {
  @override
  Future<ByteData> load(String key) async {
    throw FlutterError('Unable to load asset: $key');
  }
}
