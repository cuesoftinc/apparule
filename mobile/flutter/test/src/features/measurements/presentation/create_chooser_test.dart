import 'package:apparule/src/core/ui/choice_card.dart';
import 'package:apparule/src/features/auth/data/auth_repository_fake.dart';
import 'package:apparule/src/features/earnings/data/earnings_repository_fake.dart';
import 'package:apparule/src/features/earnings/presentation/designer_onboarding_screen.dart';
import 'package:apparule/src/features/feed/presentation/composer_screen.dart';
import 'package:apparule/src/features/measurements/presentation/capture_screen.dart';
import 'package:apparule/src/features/measurements/presentation/guide_screen.dart';
import 'package:apparule/src/features/profile/data/signed_in_viewer.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../../helpers/boot_app.dart';
import '../../../../helpers/open_create_chooser.dart';

/// The ➕ create chooser (M-11, canvas 548:2725): the centre tab opens a
/// two-option sheet — "Take Measurements" preserves the guide-first-run
/// capture entry; "Post an Outfit" is designer-gated (C13 for
/// non-designers; designers see the fit-data subtitle and route to the
/// C15 composer).
void main() {
  Future<void> bootAndOpenChooser(
    WidgetTester tester, {
    String viewer = 'temi.adeyemi',
    Map<String, Object> preferences = const <String, Object>{},
    SignedInViewer? signedInViewer,
  }) async {
    await pumpBootedApp(
      tester,
      reducedMotion: true,
      authRepository: AuthRepositoryFake(
        initialSession: AuthRepositoryFake.seedSession,
      ),
      earningsRepository: EarningsRepositoryFake(
        viewer: viewer,
        resolveDelay: Duration.zero,
      ),
      preferences: preferences,
      signedInViewer: signedInViewer,
    );
    await openCreateChooser(tester);
  }

  testWidgets('the chooser sheet shows its options (never a '
      'direct camera push)', (tester) async {
    await bootAndOpenChooser(tester);

    expect(find.text('Create'), findsWidgets);
    // Take Measurements, Post an Outfit and the More row that opens Go Live.
    expect(find.byType(ChoiceCard), findsNWidgets(3));
    expect(find.text('Take Measurements'), findsOneWidget);
    expect(find.text('Two photos — about a minute'), findsOneWidget);
    expect(find.text('Post an Outfit'), findsOneWidget);
    expect(find.text('Story, Reel or Go Live'), findsOneWidget);
    // No capture surface yet — the chooser interposes.
    expect(find.byType(CaptureScreen), findsNothing);
    expect(find.byType(CaptureGuideScreen), findsNothing);
  });

  testWidgets('Take measurements → the guide on FIRST run (the persisted '
      'flag logic survives behind the chooser)', (tester) async {
    await bootAndOpenChooser(tester);

    await tester.tap(find.text('Take Measurements'));
    await tester.pumpAndSettle();

    expect(find.byType(CaptureGuideScreen), findsOneWidget);
  });

  testWidgets('Take measurements → straight to capture once the guide flag '
      'is set', (tester) async {
    await bootAndOpenChooser(
      tester,
      preferences: <String, Object>{'capture_guide_seen': true},
    );

    await tester.tap(find.text('Take Measurements'));
    // The viewfinder animates (MI-12) — bounded pumps.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.byType(CaptureScreen), findsOneWidget);
    expect(find.byType(CaptureGuideScreen), findsNothing);
  });

  testWidgets('Post an outfit (non-designer) carries the become-a-designer '
      'subtitle and routes to C13', (tester) async {
    await bootAndOpenChooser(tester);

    expect(find.text('Become a designer to post'), findsOneWidget);
    expect(find.text('Share a look with its fit data'), findsNothing);

    await tester.tap(find.text('Post an Outfit'));
    await tester.pumpAndSettle();

    expect(find.byType(DesignerOnboardingScreen), findsOneWidget);
  });

  testWidgets('Post an outfit (designer) carries the fit-data subtitle and '
      'routes to the C15 composer', (tester) async {
    await bootAndOpenChooser(tester, viewer: 'maisonadaora');

    expect(find.text('Share a look with its fit data'), findsOneWidget);
    expect(find.text('Become a designer to post'), findsNothing);

    await tester.tap(find.text('Post an Outfit'));
    await tester.pumpAndSettle();

    expect(find.byType(ComposerScreen), findsOneWidget);
    expect(find.byType(DesignerOnboardingScreen), findsNothing);
  });

  testWidgets('the designer gate is the signed-in account from /me, not the '
      'payout-account status', (tester) async {
    await bootAndOpenChooser(
      tester,
      signedInViewer: const SignedInViewer(
        id: 'acct-ada',
        username: 'ada.okafor',
        displayName: 'Ada Okafor',
        isDesigner: true,
      ),
    );

    expect(find.text('Share a look with its fit data'), findsOneWidget);
    expect(find.text('Become a designer to post'), findsNothing);
  });
}
