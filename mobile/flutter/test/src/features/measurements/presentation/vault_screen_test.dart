import 'dart:convert';
import 'dart:math' as math;

import 'package:apparule/src/core/theme/tokens/layout_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/accuracy_disclaimer.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/capture_option_card.dart';
import 'package:apparule/src/core/ui/chip.dart';
import 'package:apparule/src/core/ui/empty_state.dart';
import 'package:apparule/src/core/ui/flat_list.dart';
import 'package:apparule/src/core/ui/floating_action_bar.dart';
import 'package:apparule/src/core/ui/measurement_row.dart';
import 'package:apparule/src/core/ui/pressable.dart';
import 'package:apparule/src/features/auth/data/auth_repository_fake.dart';
import 'package:apparule/src/features/measurements/data/capture_draft_store.dart';
import 'package:apparule/src/features/measurements/data/measurement_repository_fake.dart';
import 'package:apparule/src/features/measurements/domain/measurement_session.dart';
import 'package:apparule/src/features/measurements/presentation/guide_screen.dart';
import 'package:apparule/src/features/measurements/presentation/manual_entry_screen.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:share_plus_platform_interface/share_plus_platform_interface.dart';

import '../../../../helpers/boot_app.dart';
import '../../../../helpers/notched.dart';

/// C7 over the seeded fake, in the Figma `Measurements` layout: the freshness
/// eyebrow and read-out, one Measurement Row per METRIC (tap opens the
/// history sheet with per-session delete, a row's measure corrects the latest
/// value), the consent note with the B4 rights links, and Retake and Share.
void main() {
  final fakeShare = _FakeSharePlatform();
  late SharePlatform originalPlatform;

  setUpAll(() {
    originalPlatform = SharePlatform.instance;
    SharePlatform.instance = fakeShare;
  });

  tearDownAll(() {
    SharePlatform.instance = originalPlatform;
  });

  setUp(() {
    fakeShare.lastParams = null;
  });

  Future<void> bootToVault(
    WidgetTester tester, {
    MeasurementRepositoryFake? measurementRepository,
    Map<String, Object> preferences = const <String, Object>{},
  }) async {
    // A tall phone: the ListView virtualizes below the default 600px, and
    // a window 600 or wider is an iPad, which draws the 3D body band too.
    tester.view.physicalSize = const Size(400, 1700);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await pumpBootedApp(
      tester,
      reducedMotion: true,
      authRepository: AuthRepositoryFake(
        initialSession: AuthRepositoryFake.seedSession,
      ),
      measurementRepository: measurementRepository,
      preferences: preferences,
    );
    routerOf(tester).go(const VaultRoute().location);
    await tester.pumpAndSettle();
  }

  testWidgets('renders the freshness read-out and one row per metric with '
      'the latest value', (tester) async {
    await bootToVault(tester);

    // Newest seeded session is the 12-day scan, its 0.68 waist to verify:
    // the read-out says so, never Up to Date beside a value to check (the
    // capture result's and the web's rule).
    expect(find.text('Measured 12 Days Ago'), findsOneWidget);
    expect(find.text('Your Measurements'), findsOneWidget);
    expect(find.text('1 Field to Verify'), findsOneWidget);
    expect(
      find.text('Check these with a tape for best accuracy.'),
      findsOneWidget,
    );
    expect(find.text('Up to Date'), findsNothing);
    expect(find.text('Retake'), findsOneWidget);

    // Metric-centric: one row per A-10 women-template field.
    expect(find.byType(AppMeasurementRow, skipOffstage: false), findsWidgets);
    expect(find.text('Shoulder'), findsOneWidget);
    expect(find.text('Bust'), findsOneWidget);
    expect(
      find.byType(AccuracyDisclaimer, skipOffstage: false),
      findsOneWidget,
    );

    // Latest values lead their rows (42.5 cm canonical, inches by default,
    // A-9); the 0.68 waist reads as Verify.
    expect(find.text('16.7 in'), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp(r', Verify$')), findsOneWidget);

    await tester.scrollUntilVisible(
      find.text('Download My Data'),
      400,
      scrollable: find.byType(Scrollable).first,
    );
    expect(
      find.text(
        'Sessions are kept until you delete them. A snapshot is shared '
        'only when you send a request.',
      ),
      findsOneWidget,
    );
    expect(find.text('Download My Data'), findsOneWidget);
    expect(find.text('Delete All Measurements'), findsOneWidget);
  });

  testWidgets('an unsaved capture shows its chip above Retake, and takes no '
      'room when there is none', (tester) async {
    await bootToVault(tester);
    final slot = find.byWidgetPredicate(
      (w) => w.runtimeType.toString() == '_UnsavedCapture',
    );
    final retake = find.text('Retake');
    expect(find.text('1 unsaved capture'), findsNothing);
    expect(tester.getSize(slot).height, 0);
    final resting = tester.getRect(retake).top;
    final restingButton = tester.getRect(
      find.ancestor(of: retake, matching: find.byType(Button)),
    );
    expect(tester.getRect(slot).bottom, restingButton.top);

    final drafts = ProviderScope.containerOf(
      tester.element(slot),
    ).read(captureDraftStoreProvider);
    await drafts.write(
      CaptureDraft(
        front: Uint8List.fromList(<int>[1]),
        side: Uint8List.fromList(<int>[2]),
        heightCm: 170,
      ),
    );
    await tester.pumpAndSettle();
    final chip = tester.getRect(
      find.ancestor(
        of: find.text('1 unsaved capture'),
        matching: find.byType(AppChip),
      ),
    );
    final button = tester.getRect(
      find.ancestor(of: retake, matching: find.byType(Button)),
    );
    expect(tester.getRect(retake).top, resting);
    expect(button.top - chip.bottom, 12);

    await drafts.clear();
    await tester.pumpAndSettle();
    expect(find.text('1 unsaved capture'), findsNothing);
    expect(tester.getSize(slot).height, 0);
  });

  testWidgets('Retake opens the capture-options sheet; the camera card '
      'launches the capture flow (guide on first run)', (tester) async {
    await bootToVault(tester);

    await tester.tap(find.text('Retake'));
    await tester.pumpAndSettle();

    expect(find.text('Retake Your Measurements'), findsOneWidget);
    expect(find.byType(CaptureOptionCard), findsNWidgets(2));

    await tester.tap(find.text('Use your camera'));
    await tester.pumpAndSettle();

    expect(find.byType(CaptureGuideScreen), findsOneWidget);
  });

  testWidgets('the manual option card opens manual entry', (tester) async {
    await bootToVault(tester);

    await tester.tap(find.text('Retake'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Enter manually'));
    await tester.pumpAndSettle();

    expect(find.byType(ManualEntryScreen), findsOneWidget);
  });

  testWidgets('deleting a session re-derives the vault with the "Session '
      'deleted" toast (D48)', (tester) async {
    await bootToVault(tester);

    await tester.tap(find.text('History'));
    await tester.pumpAndSettle();

    // All three seeded sessions are listed.
    expect(find.text('Session History'), findsOneWidget);
    expect(find.bySemanticsLabel('Delete Session'), findsNWidgets(3));

    // Delete the newest (42.5 cm / 16.7 in) session → the card
    // re-derives to the manual session's 42.2 cm (16.6 in) and the
    // header ages to the 58-day manual.
    await tester.tap(find.bySemanticsLabel('Delete Session').first);
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('Delete Session'), findsNWidgets(2));
    expect(find.text('Session deleted'), findsOneWidget);

    // Dismiss the sheet via its barrier.
    await tester.tapAt(const Offset(20, 20));
    await tester.pumpAndSettle();

    expect(find.text('16.6 in'), findsOneWidget);
    expect(find.text('16.7 in'), findsNothing);
    expect(find.text('Measured 58 Days Ago'), findsOneWidget);
    expect(find.text('Aging'), findsOneWidget);
    expect(
      find.text('Last measured 58 days ago · 18 measurements'),
      findsOneWidget,
    );
  });

  testWidgets('History lists every session, newest first, with export and '
      'delete', (tester) async {
    await bootToVault(tester);

    await tester.tap(find.text('History'));
    await tester.pumpAndSettle();

    expect(find.text('Session History'), findsOneWidget);
    expect(find.bySemanticsLabel('Export Session'), findsNWidgets(3));
    expect(find.bySemanticsLabel('Delete Session'), findsNWidgets(3));

    await tester.tap(find.bySemanticsLabel('Delete Session').first);
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('Delete Session'), findsNWidgets(2));
    expect(find.text('Session deleted'), findsOneWidget);
  });

  testWidgets('a row opens its measure to correct the latest value through '
      'the repository, and the history sparkline rides the sheet', (
    tester,
  ) async {
    await bootToVault(tester);

    expect(find.text('16.7 in'), findsOneWidget);
    await tester.tap(find.text('Shoulder'));
    await tester.pumpAndSettle();
    expect(find.text('Save'), findsOneWidget);

    await tester.enterText(find.bySemanticsLabel('Shoulder value'), '17');
    await tester.pump();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(find.text('16.7 in'), findsNothing);
    expect(find.text('17.0 in'), findsOneWidget);
  });

  testWidgets('a failed delete rolls back with the shared toast, never '
      'silently (MI-18 / CLASS 4)', (tester) async {
    final repository = MeasurementRepositoryFake();
    await bootToVault(tester, measurementRepository: repository);

    await tester.tap(find.text('History'));
    await tester.pumpAndSettle();

    repository.failNext = Exception('server 500');
    await tester.tap(find.bySemanticsLabel('Delete Session').first);
    await tester.pumpAndSettle();

    // The row stays and the failure toasts.
    expect(find.bySemanticsLabel('Delete Session'), findsNWidgets(3));
    expect(find.text('Something went wrong — try again.'), findsOneWidget);
  });

  testWidgets('per-session export sheet offers PDF and CSV; the share sheet '
      'receives the file (PLAT-004, F2-9, #387)', (tester) async {
    await bootToVault(tester);
    await tester.tap(find.text('History'));
    await tester.pumpAndSettle();

    expect(find.bySemanticsLabel('Export Session'), findsNWidgets(3));

    // Tap export on the first session -> opens export sheet
    await tester.tap(find.bySemanticsLabel('Export Session').first);
    await tester.pumpAndSettle();

    // Export sheet offers PDF and CSV
    expect(find.text('Export Session'), findsWidgets);
    expect(find.text('PDF'), findsOneWidget);
    expect(find.text('CSV'), findsOneWidget);

    // Pick PDF
    await tester.tap(find.text('PDF'));
    await tester.pumpAndSettle();

    // Share sheet receives the PDF file
    expect(fakeShare.lastParams, isNotNull);
    expect(fakeShare.lastParams!.files, hasLength(1));
    expect(fakeShare.lastParams!.fileNameOverrides?.first, endsWith('.pdf'));
    final pdfFile = fakeShare.lastParams!.files!.first;
    expect(pdfFile.mimeType, 'application/pdf');
    final pdfBytes = await pdfFile.readAsBytes();
    final pdfContent = latin1.decode(pdfBytes);
    expect(pdfContent, startsWith('%PDF-1.4'));
    expect(pdfContent, contains(r'Shoulder: 16.7 in \(42.5 cm\)'));

    // The history sheet is still open — tap export again to test CSV
    await tester.tap(find.bySemanticsLabel('Export Session').first);
    await tester.pumpAndSettle();

    expect(find.text('CSV'), findsOneWidget);
    await tester.tap(find.text('CSV'));
    await tester.pumpAndSettle();

    // Share sheet receives the CSV file
    expect(fakeShare.lastParams!.files, hasLength(1));
    expect(fakeShare.lastParams!.fileNameOverrides?.first, endsWith('.csv'));
    final csvFile = fakeShare.lastParams!.files!.first;
    expect(csvFile.mimeType, 'text/csv');
    final csvContent = await csvFile.readAsString();
    expect(csvContent, startsWith('Measurement,Inches,Centimetres'));
    expect(csvContent, contains('Shoulder,16.7 in,42.5 cm'));
  });

  testWidgets('top Share button opens the share options sheet offering '
      'Text, PDF, and CSV', (tester) async {
    await bootToVault(tester);

    await tester.tap(find.text('Share'));
    await tester.pumpAndSettle();

    expect(find.text('Share Measurements'), findsOneWidget);
    expect(find.text('Text message (WhatsApp, SMS)'), findsOneWidget);
    expect(find.text('PDF'), findsOneWidget);
    expect(find.text('CSV'), findsOneWidget);

    // Pick PDF from top share
    await tester.tap(find.text('PDF'));
    await tester.pumpAndSettle();

    expect(fakeShare.lastParams, isNotNull);
    expect(fakeShare.lastParams!.files, hasLength(1));
    expect(fakeShare.lastParams!.fileNameOverrides?.first, endsWith('.pdf'));
    final pdfBytes = await fakeShare.lastParams!.files!.first.readAsBytes();
    final pdfContent = latin1.decode(pdfBytes);
    expect(pdfContent, startsWith('%PDF-1.4'));
    expect(pdfContent, contains(r'Shoulder: 16.7 in \(42.5 cm\)'));
  });

  testWidgets('rows are 60 high flat rows on the 20 margin, the lead and the '
      'toggles reach 44, and the last row clears the floating bar', (
    tester,
  ) async {
    await bootToVault(tester);

    final row = tester.getRect(find.byType(AppMeasurementRow).first);
    expect(row.height, AppLayoutTokens.rowHeight);
    expect(row.left, AppLayoutTokens.pageMargin);
    expect(row.right, 400 - AppLayoutTokens.pageMargin);
    expect(
      tester
          .getSize(
            find.ancestor(
              of: find.text('History'),
              matching: find.byType(AppPressable),
            ),
          )
          .height,
      greaterThanOrEqualTo(44),
      reason: 'History',
    );
    final unit = find.ancestor(
      of: find.text('cm'),
      matching: find.byType(AppPressable),
    );
    expect(
      tester.getSize(unit).height,
      greaterThanOrEqualTo(44),
      reason: 'cm ${unit.evaluate().length} ${tester.getRect(unit)}',
    );

    await tester.drag(find.byType(Scrollable).first, const Offset(0, -20000));
    await tester.pumpAndSettle();
    final bar = tester.getRect(find.byType(FloatingActionBar));
    final links = tester.getRect(find.text('Delete All Measurements'));
    expect(links.bottom, lessThanOrEqualTo(bar.top));
    expect(
      tester
          .getSize(
            find.ancestor(
              of: find.text('Delete All Measurements'),
              matching: find.byType(AppPressable),
            ),
          )
          .height,
      greaterThanOrEqualTo(44),
    );
  });

  testWidgets('the sessions, share and export sheets use 60 high flat rows '
      'with a 20 margin', (tester) async {
    await bootToVault(tester);

    await tester.tap(find.text('History'));
    await tester.pumpAndSettle();
    // A row is the 60 row; its date and its detail line (which may wrap) are
    // measured by type, 8 above and below with 2 between.
    for (var i = 0; i < 3; i++) {
      final row = find.byType(AppFlatRow).at(i);
      final lines = <double>[
        for (final text
            in find.descendant(of: row, matching: find.byType(Text)).evaluate())
          tester.getSize(find.byWidget(text.widget)).height,
      ];
      expect(lines, hasLength(2), reason: 'session row $i: date and detail');
      expect(
        tester.getSize(row).height,
        math.max(
          AppLayoutTokens.rowHeight,
          2 * AppSpaceTokens.s8 + lines.first + AppSpaceTokens.s2 + lines.last,
        ),
        reason: 'session row $i',
      );
    }
    expect(find.byType(AppFlatRow), findsNWidgets(3));
    expect(
      tester.getSize(find.bySemanticsLabel('Delete Session').first).height,
      greaterThanOrEqualTo(44),
    );

    await tester.tap(find.bySemanticsLabel('Export Session').first);
    await tester.pumpAndSettle();
    final pdf = tester.getRect(
      find.ancestor(of: find.text('PDF'), matching: find.byType(AppFlatRow)),
    );
    expect(pdf.height, AppLayoutTokens.rowHeight);
    // The row's 20 inset, its 24 icon and the 16 gap put the text 60 in.
    expect(
      tester.getTopLeft(find.text('PDF')).dx - pdf.left,
      AppLayoutTokens.pageMargin + 24 + AppSpaceTokens.s16,
    );
  });

  testWidgets('an empty vault renders the vault EmptyState; its CTA opens '
      'the capture-options sheet — manual entry reachable (D17)', (
    tester,
  ) async {
    await bootToVault(
      tester,
      measurementRepository: MeasurementRepositoryFake(
        bundle: _EmptyAssetBundle(),
      ),
    );

    expect(find.byType(EmptyState), findsOneWidget);
    expect(find.text('No measurements yet'), findsOneWidget);
    expect(
      find.text(
        'Take your first scan and your measurements will show up here.',
      ),
      findsOneWidget,
    );
    // Canvas 212:5925: the capture options live behind the CTA, not
    // above the empty state.
    expect(find.byType(CaptureOptionCard), findsNothing);

    await tester.tap(find.text('Take Measurements'));
    await tester.pumpAndSettle();
    expect(find.byType(CaptureOptionCard), findsNWidgets(2));

    await tester.tap(find.text('Enter manually'));
    await tester.pumpAndSettle();
    expect(find.byType(ManualEntryScreen), findsOneWidget);
  });

  testWidgets('a load error renders recovery copy with Retry — never raw '
      'error text (D47)', (tester) async {
    final repository = _FailingVaultRepository();
    await bootToVault(tester, measurementRepository: repository);
    repository.healed = true;

    expect(find.text('The vault couldn’t load — try again'), findsOneWidget);
    expect(find.textContaining('Exception'), findsNothing);

    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(find.byType(EmptyState), findsOneWidget);
  });
  testWidgets('keeps content clear of notch and status-bar top insets', (
    tester,
  ) async {
    applyNotchedView(tester);
    await bootToVault(tester);
    await expectContentClearOfTopInsets(tester);
  });
}

/// Simulates a prod bundle: every seed lookup is a missing asset.
class _EmptyAssetBundle extends CachingAssetBundle {
  @override
  Future<ByteData> load(String key) async {
    throw FlutterError('Unable to load asset: $key');
  }
}

/// The vault list fails until [healed] (a flaky network read), then
/// serves the empty vault — the D47 Retry path's fixture. Healing is
/// caller-controlled because other providers (the C9 freshness
/// derivation) also read the vault at boot in nondeterministic order.
class _FailingVaultRepository extends MeasurementRepositoryFake {
  _FailingVaultRepository() : super(bundle: _EmptyAssetBundle());

  bool healed = false;

  @override
  Future<List<MeasurementSession>> vaultSessions() {
    if (!healed) throw Exception('server 500');
    return super.vaultSessions();
  }
}

class _FakeSharePlatform extends SharePlatform {
  ShareParams? lastParams;

  @override
  Future<ShareResult> share(ShareParams params) async {
    lastParams = params;
    return const ShareResult('success', ShareResultStatus.success);
  }
}
