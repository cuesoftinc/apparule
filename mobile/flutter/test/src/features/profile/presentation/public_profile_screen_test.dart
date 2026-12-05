import 'dart:async';

import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/ui/app_screen.dart';
import 'package:apparule/src/core/ui/avatar.dart';
import 'package:apparule/src/core/ui/empty_state.dart';
import 'package:apparule/src/core/utils/clock.dart';
import 'package:apparule/src/features/feed/data/post_repository_fake.dart';
import 'package:apparule/src/features/profile/presentation/public_profile_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart' show Override;

import '../../../../helpers/notched.dart';
import '../../../../helpers/pending_morph.dart';
import '../../../../helpers/pump_app.dart';
import '../../../../helpers/pump_variant.dart';

/// C9 designer public profile: the B6 header off the graph, the MI-7
/// morph with the unfollow confirm, the published grid.
void main() {
  final pinned = DateTime.utc(2026, 7, 22, 12);

  Future<void> pump(WidgetTester tester, String username) async {
    tester.view.physicalSize = const Size(390, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpApp(
      PublicProfileScreen(username: username),
      postRepository: PostRepositoryFake(now: () => pinned),
      overrides: <Override>[
        clockProvider.overrideWith(
          (ref) =>
              () => pinned,
        ),
      ],
    );
    await tester.pumpAndSettle();
  }

  testWidgets('renders the B6 designer header: story ring, graph '
      'counts, bio, grid', (tester) async {
    await pump(tester, 'maisonadaora');

    expect(find.text('maisonadaora'), findsWidgets);
    expect(find.text('Maison Adaora · Lagos'), findsOneWidget);
    expect(
      find.text(
        'Bridal and eveningwear, cut and beaded by hand in Lagos. '
        'Made to measure, two fittings included.',
      ),
      findsOneWidget,
    );
    // Graph-derived counts: 3 posts · 8 followers · 2 following.
    expect(find.text('3'), findsOneWidget);
    expect(find.text('8'), findsOneWidget);
    expect(find.text('2'), findsOneWidget);
    // Story-ring construction on designer headers (B6).
    final avatar = tester.widget<Avatar>(find.byType(Avatar).first);
    expect(avatar.ring, AvatarRing.gradient);
    // The photograph and the published grid beneath it.
    expect(find.byType(Image), findsNWidgets(4));
    // temi follows adaora → quiet Following + the request CTA.
    expect(find.text('Following'), findsOneWidget);
    expect(find.text('Request an Outfit'), findsOneWidget);
  });

  testWidgets('MI-7: Follow morphs to Following through the graph', (
    tester,
  ) async {
    await pump(tester, 'iyabo.asooke');

    expect(find.text('Follow'), findsOneWidget);
    await tester.tap(find.text('Follow'));
    await tester.pumpAndSettle();

    expect(find.text('Following'), findsOneWidget);
    expect(find.text('Follow'), findsNothing);
  });

  testWidgets('MI-18: the Follow morph lands while the repository is '
      'still pending — the header never skeletons (D18)', (tester) async {
    tester.view.physicalSize = const Size(390, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpApp(
      const PublicProfileScreen(username: 'iyabo.asooke'),
      postRepository: _GatedPostRepository(pinned),
      overrides: <Override>[
        clockProvider.overrideWith(
          (ref) =>
              () => pinned,
        ),
      ],
    );
    await tester.pumpAndSettle();

    await expectMorphsWhilePending(
      tester,
      trigger: find.text('Follow'),
      expectMorphed: () => expect(find.text('Following'), findsOneWidget),
    );
    // The header stayed rendered through the optimistic frame.
    expect(find.text('iyabo.asooke'), findsWidgets);
  });

  testWidgets('unfollow is never a blind toggle — the confirm sheet '
      'gates it', (tester) async {
    await pump(tester, 'maisonadaora');

    await tester.tap(find.text('Following'));
    await tester.pumpAndSettle();
    expect(find.text('Unfollow?'), findsOneWidget);
    expect(
      find.text('Their new outfits will stop showing in your feed.'),
      findsOneWidget,
    );

    // Cancel leaves the graph untouched.
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('Following'), findsOneWidget);

    // Confirm morphs back to the gradient Follow.
    await tester.tap(find.text('Following'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Unfollow @maisonadaora'));
    await tester.pumpAndSettle();
    expect(find.text('Follow'), findsOneWidget);
  });

  testWidgets('a regular account renders the private-vault variant', (
    tester,
  ) async {
    await pump(tester, 'hessa.almarri');

    expect(find.text('Hessa Al Marri'), findsOneWidget);
    expect(
      find.text('Measurements are private — shared only inside a request.'),
      findsOneWidget,
    );
    expect(find.text('Follow'), findsNothing);
    expect(find.byType(Image), findsNothing);
  });

  testWidgets('an unknown username renders the not-found state', (
    tester,
  ) async {
    await pump(tester, 'nobody.here');

    expect(find.byType(NotFoundState), findsOneWidget);
    expect(find.text('This profile is not available'), findsOneWidget);
    expect(
      find.text('It may have been removed or made private.'),
      findsOneWidget,
    );
    expect(find.text('Back'), findsWidgets);
    expect(find.byType(AppLoadFailed), findsNothing);
    expect(find.text('Retry'), findsNothing);
    expect(find.textContaining('Exception'), findsNothing);
    expect(find.textContaining('StateError'), findsNothing);
  });

  testWidgets('keeps content clear of notch and status-bar top insets', (
    tester,
  ) async {
    applyNotchedView(tester);
    await pump(tester, 'maisonadaora');
    await expectContentClearOfTopInsets(tester);
  });

  group('Public profile in every variant', () {
    for (final variant in kScreenVariants) {
      testWidgets(variant.name, (tester) async {
        await tester.pumpVariant(
          const PublicProfileScreen(username: 'iyabo.asooke'),
          variant,
          postRepository: PostRepositoryFake(now: () => pinned),
          overrides: <Override>[
            clockProvider.overrideWith(
              (ref) =>
                  () => pinned,
            ),
          ],
        );

        expect(find.text('Follow'), findsOneWidget);
        final colors = variant.mode == ThemeMode.dark
            ? AppColors.dark
            : AppColors.light;
        final handle = tester.widget<Text>(find.text('iyabo.asooke').first);
        expect(handle.style?.color, colors.textPrimary);
        expect(tester.takeException(), isNull);
      });
    }
  });
}

/// The CLASS 2 gate: `setFollow` blocks on a completer the test never
/// completes — optimism must land without the round-trip.
class _GatedPostRepository extends PostRepositoryFake {
  _GatedPostRepository(DateTime pinned) : super(now: () => pinned);

  final Completer<void> _gate = Completer<void>();

  @override
  Future<void> setFollow(String username, {required bool follow}) =>
      _gate.future;
}
