import 'package:apparule/src/core/ui/app_shell.dart';
import 'package:apparule/src/core/ui/choice_card.dart';
import 'package:apparule/src/features/auth/data/auth_repository_fake.dart';
import 'package:apparule/src/features/earnings/data/earnings_repository_fake.dart';
import 'package:apparule/src/features/earnings/presentation/designer_onboarding_screen.dart';
import 'package:apparule/src/features/feed/presentation/composer_screen.dart';
import 'package:apparule/src/features/live_events/presentation/go_live_screen.dart';
import 'package:apparule/src/features/live_events/presentation/my_events_screen.dart';
import 'package:apparule/src/features/measurements/presentation/capture_screen.dart';
import 'package:apparule/src/features/measurements/presentation/guide_screen.dart';
import 'package:apparule/src/features/profile/data/profile_repository_fake.dart';
import 'package:apparule/src/features/profile/data/roles_repository.dart'
    show myRolesProvider, organiserRole;
import 'package:apparule/src/features/profile/data/roles_repository_fake.dart';
import 'package:apparule/src/features/profile/data/signed_in_viewer.dart';
import 'package:apparule/src/features/profile/domain/profile.dart';
import 'package:apparule/src/features/profile/presentation/roles_screen.dart';
import 'package:apparule/src/features/reels/presentation/reel_record_screen.dart';
import 'package:apparule/src/features/stories/presentation/story_creator_screen.dart';
import 'package:flutter/widgets.dart' show Navigator;
import 'package:flutter_riverpod/flutter_riverpod.dart';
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
    RolesRepositoryFake? rolesRepository,
    String viewer = 'temi.adeyemi',
    Map<String, Object> preferences = const <String, Object>{},
    SignedInViewer? signedInViewer,
    Set<String> roles = const <String>{},
    ProfileRepositoryFake? profileRepository,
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
      rolesRepository: rolesRepository ?? RolesRepositoryFake(roles: roles),
      profileRepository: profileRepository,
    );
    await openCreateChooser(tester);
  }

  /// Taps a row of the open sheet and lets the sheet close and any network
  /// answer land (bounded pumps: the viewfinder animates).
  Future<void> tapRow(WidgetTester tester, String title) async {
    // The lowest rows sit below a phone-height test view until scrolled.
    await tester.ensureVisible(find.text(title));
    await tester.pumpAndSettle();
    await tester.tap(find.text(title));
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  testWidgets('the chooser sheet shows measure and post, and Go Live '
      'explained (never a direct camera push)', (tester) async {
    await bootAndOpenChooser(tester);

    expect(find.text('Create'), findsWidgets);
    expect(find.byType(ChoiceCard), findsNWidgets(4));
    expect(find.text('Go Live'), findsOneWidget);
    expect(
      find.text('Live is for designers and organisers'),
      findsOneWidget,
    );
    expect(find.text('Host an Event'), findsNothing);
    expect(find.text('Take Measurements'), findsOneWidget);
    expect(find.text('Two photos — about a minute'), findsOneWidget);
    expect(find.text('Post an Outfit'), findsOneWidget);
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

  testWidgets('an adult designer opens Go Live from the chooser', (
    tester,
  ) async {
    await bootAndOpenChooser(
      tester,
      signedInViewer: const SignedInViewer(
        id: 'acct-ada',
        username: 'ada.okafor',
        displayName: 'Ada Okafor',
        isDesigner: true,
        isAdult: true,
      ),
    );

    expect(find.text('Stream to your followers now'), findsOneWidget);
    // A designer's list also carries Sketch to 3D, so Go Live can sit
    // below the fold of the test window.
    await tester.ensureVisible(find.text('Go Live'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Go Live'));
    await tester.pumpAndSettle();

    expect(find.byType(GoLiveScreen), findsOneWidget);
  });

  testWidgets('an under-18 designer reads why Go Live is closed', (
    tester,
  ) async {
    await bootAndOpenChooser(
      tester,
      signedInViewer: const SignedInViewer(
        id: 'acct-ada',
        username: 'ada.okafor',
        displayName: 'Ada Okafor',
        isDesigner: true,
      ),
    );

    expect(find.text('Live is for accounts aged 18 and over'), findsOneWidget);
    await tester.tap(find.text('Go Live'));
    await tester.pumpAndSettle();
    expect(find.byType(GoLiveScreen), findsNothing);
  });

  testWidgets('an organiser sees Host an Event and Go Live, both open', (
    tester,
  ) async {
    await bootAndOpenChooser(
      tester,
      roles: const <String>{organiserRole},
    );

    expect(
      find.text('Set a date, sell tickets, invite designers'),
      findsOneWidget,
    );
    expect(find.text('Stream to your followers now'), findsOneWidget);
    await tester.tap(find.text('Host an Event'));
    await tester.pumpAndSettle();

    expect(find.byType(MyEventsScreen), findsOneWidget);
  });

  testWidgets('an organiser role switched on elsewhere shows without a '
      'restart', (tester) async {
    final roles = RolesRepositoryFake();
    await bootAndOpenChooser(tester, rolesRepository: roles);
    expect(find.text('Host an Event'), findsNothing);
    // The roles are read once; the web then turns the role on.
    final container = ProviderScope.containerOf(
      tester.element(find.byType(AppShell)),
    );
    expect(await container.read(myRolesProvider.future), isEmpty);
    await roles.enable(organiserRole);
    Navigator.of(tester.element(find.byType(ChoiceCard).first)).pop();
    await tester.pumpAndSettle();

    await openCreateChooser(tester);

    expect(find.text('Host an Event'), findsOneWidget);
  });

  group('every row does something when tapped', () {
    testWidgets('Take Measurements opens capture when the account answers '
        'after the sheet has closed (a real network read)', (tester) async {
      await bootAndOpenChooser(
        tester,
        profileRepository: _SlowProfile(const Duration(milliseconds: 900)),
      );
      await tapRow(tester, 'Take Measurements');
      expect(tester.takeException(), isNull);
      expect(find.byType(CaptureGuideScreen), findsOneWidget);
    });

    testWidgets('Post an Outfit opens become-a-designer', (tester) async {
      await bootAndOpenChooser(tester);
      await tapRow(tester, 'Post an Outfit');
      expect(find.byType(DesignerOnboardingScreen), findsOneWidget);
    });

    testWidgets('Story opens the story camera', (tester) async {
      await bootAndOpenChooser(tester);
      await tapRow(tester, 'Story');
      expect(find.byType(StoryCreatorScreen), findsOneWidget);
    });

    testWidgets('Reel (designers) opens the Reel camera', (tester) async {
      await bootAndOpenChooser(tester, viewer: 'maisonadaora');
      expect(find.text('Up to 20 seconds'), findsOneWidget);
      await tapRow(tester, 'Reel');
      expect(find.byType(ReelRecordScreen), findsOneWidget);
    });

    testWidgets('a closed Go Live says why and offers the roles', (
      tester,
    ) async {
      await bootAndOpenChooser(tester);
      await tapRow(tester, 'Go Live');
      expect(find.byType(GoLiveScreen), findsNothing);
      // The sheet closed and the reason shows as a toast with its way on.
      expect(find.byType(ChoiceCard), findsNothing);
      expect(find.text('Live is for designers and organisers'), findsOneWidget);
      await tester.tap(find.text('Account Roles'));
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.byType(RolesScreen), findsOneWidget);
    });

    testWidgets('an under-18 Go Live says why, with nowhere to go', (
      tester,
    ) async {
      await bootAndOpenChooser(
        tester,
        signedInViewer: const SignedInViewer(
          id: 'acct-ada',
          username: 'ada.okafor',
          displayName: 'Ada Okafor',
          isDesigner: true,
        ),
      );
      await tapRow(tester, 'Go Live');
      expect(find.byType(GoLiveScreen), findsNothing);
      expect(find.byType(ChoiceCard), findsNothing);
      expect(
        find.text('Live is for accounts aged 18 and over'),
        findsOneWidget,
      );
      expect(find.text('Account Roles'), findsNothing);
    });
  });
}

/// The account read answers after [delay], as the API does, so the sheet
/// that asked has long closed by then.
class _SlowProfile extends ProfileRepositoryFake {
  _SlowProfile(this.delay);

  final Duration delay;

  @override
  Future<Profile?> me() async {
    await Future<void>.delayed(delay);
    return super.me();
  }
}
