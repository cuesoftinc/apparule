import 'package:apparule/src/core/theme/tokens/layout_tokens.dart';
import 'package:apparule/src/core/ui/manual_measure_row.dart';
import 'package:apparule/src/core/ui/scroll_inset.dart';
import 'package:apparule/src/features/auth/data/auth_repository_fake.dart';
import 'package:apparule/src/features/measurements/presentation/manual_entry_view_model.dart';
import 'package:apparule/src/features/measurements/presentation/vault_screen.dart';
import 'package:apparule/src/features/profile/data/profile_repository_fake.dart';
import 'package:apparule/src/features/profile/domain/profile.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../../helpers/boot_app.dart';
import '../../../../helpers/top_bar_action.dart';

/// MI-13 manual entry: the A-10 tailor templates select the field set
/// (seeded profile = women; a null template interposes the one-time
/// chooser), advisory ranges (never a hard block), save gated only on
/// having a value, saved sessions land in the vault as `method: manual`.
void main() {
  Future<void> bootToManualEntry(
    WidgetTester tester, {
    ProfileRepositoryFake? profileRepository,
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
    );
    routerOf(tester).go(const ManualEntryRoute().location);
    await tester.pumpAndSettle();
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

    // No value yet → the save check in the top bar is disabled.
    expect(topBarActionEnabled(tester, 'Save to Vault'), isFalse);
    await tester.tap(topBarAction('Save to Vault'));
    await tester.pumpAndSettle();
    expect(find.byType(VaultScreen), findsNothing);
  });

  testWidgets('saving a value creates a manual vault session', (tester) async {
    await bootToManualEntry(tester);

    // Entry is inches by default (A-9): 21 in stores 53.3 canonical cm.
    await tester.enterText(find.bySemanticsLabel('Shoulder value'), '21');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();

    expect(topBarActionEnabled(tester, 'Save to Vault'), isTrue);
    await tester.tap(topBarAction('Save to Vault'));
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
    expect(topBarActionEnabled(tester, 'Save to Vault'), isTrue);
    await tester.tap(topBarAction('Save to Vault'));
    await tester.pumpAndSettle();
    expect(find.byType(VaultScreen), findsOneWidget);
    expect(find.text('90.0 in'), findsOneWidget);
  });

  testWidgets('a profile without a template gets the one-time chooser; '
      'the pick persists and swaps the rows in', (tester) async {
    final profileRepository = _NoTemplateProfileFake();
    await bootToManualEntry(tester, profileRepository: profileRepository);

    // Chooser replaces the rows — no measure inputs, no save check yet.
    expect(topBarAction('Save to Vault'), findsNothing);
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

  testWidgets('Save is the top bar check, the cards pad 20 and sit 12 apart, '
      'and the camera link ends the list after the last card', (tester) async {
    await bootToManualEntry(tester, size: const Size(390, 844));

    expect(topBarAction('Save to Vault'), findsOneWidget);
    final first = tester.getRect(find.byType(ManualMeasureRow).first);
    expect(first.left, AppLayoutTokens.pageMargin);
    expect(
      tester.getTopLeft(find.text('Shoulder')).dx - first.left,
      greaterThanOrEqualTo(AppLayoutTokens.cardPadding),
    );
    final second = tester.getRect(find.byType(ManualMeasureRow).at(1));
    expect(second.top - first.bottom, AppLayoutTokens.itemGap);

    await tester.scrollUntilVisible(
      find.text('Use the Camera Instead'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    final tail = tester.getRect(find.byType(AppScreenTail));
    final last = tester.getRect(find.byType(ManualMeasureRow).last);
    expect(last.bottom, lessThanOrEqualTo(tail.top));
    expect(
      find.descendant(
        of: find.byType(AppScreenTail),
        matching: find.text('Use the Camera Instead'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byType(AppScreenTail),
        matching: find.text('Save to Vault'),
      ),
      findsNothing,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('every tap on a card is 44 or more: the value field and the '
      'unit switch', (tester) async {
    await bootToManualEntry(tester, size: const Size(390, 844));

    final field = tester.getSize(find.bySemanticsLabel('Shoulder value'));
    expect(field.height, greaterThanOrEqualTo(44));
    final unit = tester.getSize(
      find.bySemanticsLabel(RegExp('Switch to (cm|in)')).first,
    );
    expect(unit.width, greaterThanOrEqualTo(44));
    expect(unit.height, greaterThanOrEqualTo(44));
  });

  testWidgets('an iPad lays the rows in columns, the actions end the content', (
    tester,
  ) async {
    await bootToManualEntry(tester, size: const Size(1366, 1024));
    // Height and Weight lead: the first measurement row starts run two.
    final shoulder = tester.getRect(find.byType(ManualMeasureRow).at(1));
    final bust = tester.getRect(find.byType(ManualMeasureRow).at(2));
    expect(bust.top, closeTo(shoulder.top, 1), reason: 'side by side');
    expect(shoulder.width, lessThan(600));
    final save = tester.getRect(topBarAction('Save to Vault'));
    expect(save.right, greaterThan(1366 / 2), reason: 'top bar, trailing');
    await tester.scrollUntilVisible(
      find.text('Use the Camera Instead'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    final tail = tester.getRect(find.byType(AppScreenTail));
    expect(
      tail.top,
      greaterThanOrEqualTo(
        tester.getRect(find.byType(ManualMeasureRow).last).bottom,
      ),
      reason: 'the camera link ends the rows',
    );
    expect(tester.takeException(), isNull);
  });
}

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
