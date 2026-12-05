import 'dart:async';

import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/ui/user_row.dart';
import 'package:apparule/src/features/feed/data/post_repository_fake.dart';
import 'package:apparule/src/features/profile/presentation/follow_list_screen.dart';
import 'package:apparule/src/features/profile/presentation/follow_list_view_model.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../helpers/notched.dart';
import '../../../../helpers/pending_morph.dart';
import '../../../../helpers/pump_app.dart';
import '../../../../helpers/pump_variant.dart';

/// C12 followers/following: count-titled tabs over UserRow lists, the
/// MI-7 morph mutating the same graph every header derives from.
void main() {
  final pinned = DateTime.utc(2026, 7, 22, 12);

  Future<void> pump(
    WidgetTester tester, {
    FollowListKind kind = FollowListKind.followers,
  }) async {
    tester.view.physicalSize = const Size(390, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpApp(
      FollowListScreen(username: 'maisonadaora', initialKind: kind),
      postRepository: PostRepositoryFake(now: () => pinned),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('followers mirror the seed graph, designers carry the '
      'morph, community rows stay plain', (tester) async {
    await pump(tester);

    expect(find.text('8 followers'), findsOneWidget);
    expect(find.text('2 following'), findsOneWidget);
    expect(find.byType(UserRow), findsNWidgets(8));
    // Designer follower rows carry meta + morph; community rows none.
    expect(find.text('Iyabo Aso-Oke House · designer'), findsOneWidget);
    expect(find.text('Chloe Mensah-Roberts'), findsOneWidget);
    // temi follows none of adaora's followers → all designer rows read
    // Follow (iyabo/yaba/aisha aren't followed by temi... yaba is).
    expect(find.text('Following'), findsOneWidget); // yabathreadclub
  });

  testWidgets('the tabs switch lists', (tester) async {
    await pump(tester);

    await tester.tap(find.text('2 following'));
    await tester.pumpAndSettle();

    // adaora follows iyabo.asooke + yabathreadclub.
    expect(find.byType(UserRow), findsNWidgets(2));
    expect(find.text('iyabo.asooke'), findsOneWidget);
    expect(find.text('yabathreadclub'), findsOneWidget);
  });

  testWidgets('MI-7 from a row: Follow morphs and the graph moves', (
    tester,
  ) async {
    await pump(tester, kind: FollowListKind.following);

    // iyabo.asooke is not followed by the viewer → gradient Follow.
    final followButtons = find.text('Follow');
    expect(followButtons, findsOneWidget);

    await tester.tap(followButtons);
    await tester.pumpAndSettle();
    expect(find.text('Follow'), findsNothing);
    expect(find.text('Following'), findsNWidgets(2));
  });

  testWidgets('MI-18: the row morph lands while the repository is still '
      'pending — the list never skeletons (D19)', (tester) async {
    tester.view.physicalSize = const Size(390, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpApp(
      const FollowListScreen(
        username: 'maisonadaora',
        initialKind: FollowListKind.following,
      ),
      postRepository: _GatedPostRepository(pinned),
    );
    await tester.pumpAndSettle();

    // iyabo.asooke is not followed by the viewer → gradient Follow.
    await expectMorphsWhilePending(
      tester,
      trigger: find.text('Follow'),
      expectMorphed: () => expect(find.text('Following'), findsNWidgets(2)),
    );
    // Both rows stayed rendered through the optimistic frame.
    expect(find.byType(UserRow), findsNWidgets(2));
  });

  testWidgets('unfollow from a row goes through the confirm sheet', (
    tester,
  ) async {
    await pump(tester, kind: FollowListKind.following);

    await tester.tap(find.text('Following'));
    await tester.pumpAndSettle();
    expect(find.text('Unfollow?'), findsOneWidget);

    await tester.tap(find.text('Unfollow @yabathreadclub'));
    await tester.pumpAndSettle();
    expect(find.text('Following'), findsNothing);
    expect(find.text('Follow'), findsNWidgets(2));
  });

  testWidgets('keeps content clear of notch and status-bar top insets', (
    tester,
  ) async {
    applyNotchedView(tester);
    await pump(tester);
    await expectContentClearOfTopInsets(tester);
  });

  group('Followers in every variant', () {
    for (final variant in kScreenVariants) {
      testWidgets(variant.name, (tester) async {
        await tester.pumpVariant(
          const FollowListScreen(
            username: 'maisonadaora',
            initialKind: FollowListKind.followers,
          ),
          variant,
          postRepository: PostRepositoryFake(now: () => pinned),
        );
        final colors = variant.mode == ThemeMode.dark
            ? AppColors.dark
            : AppColors.light;

        expect(
          tester.widget<Scaffold>(find.byType(Scaffold)).backgroundColor,
          colors.bgGround,
        );
        expect(find.text('8 followers'), findsOneWidget);
        expect(find.byType(UserRow), findsWidgets);
        expect(tester.takeException(), isNull);
      });
    }
  });
}

/// The CLASS 2 gate: `setFollow` blocks on a completer the test never
/// completes — the per-row morph must land without the round-trip.
class _GatedPostRepository extends PostRepositoryFake {
  _GatedPostRepository(DateTime pinned) : super(now: () => pinned);

  final Completer<void> _gate = Completer<void>();

  @override
  Future<void> setFollow(String username, {required bool follow}) =>
      _gate.future;
}
