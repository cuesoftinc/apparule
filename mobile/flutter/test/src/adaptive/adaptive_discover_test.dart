import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/core/ui/chip.dart';
import 'package:apparule/src/core/ui/reel_grid_tile.dart';
import 'package:apparule/src/core/ui/search_field.dart';
import 'package:apparule/src/core/ui/side_rail.dart';
import 'package:apparule/src/core/ui/state_message.dart';
import 'package:apparule/src/core/ui/tab_bar.dart';
import 'package:apparule/src/core/ui/ui_kit.dart' show AppPhoto;
import 'package:apparule/src/features/auth/data/auth_repository_fake.dart';
import 'package:apparule/src/features/feed/data/post_repository.dart';
import 'package:apparule/src/features/feed/presentation/post_detail_screen.dart';
import 'package:flutter/gestures.dart' show kLongPressTimeout;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/boot_app.dart';
import 'adaptive_helpers.dart';

/// Discover on the iPad frames: the page it fills beside the rail, the one
/// picture grid tile at the column count the page takes, the error state with
/// the search field alone, and every tap, scroll, drag, fling and swipe.
class _FailingPosts implements PostRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => throw StateError('offline');
}

/// The iPad windows and the page Discover fills beside the rail (C84): the
/// content between the page margins, and the tile its columns make.
const List<Size> _windows = <Size>[
  Size(744, 1133),
  Size(834, 1194),
  Size(1133, 744),
  Size(1366, 1024),
];

({double left, double content, double tileW, double tileH}) _pageOf(
  Size window,
  double railRight,
) {
  final margin = AdaptiveMetrics.pageMargin(window.width);
  final content = window.width - railRight - 2 * margin;
  final columns = AdaptiveMetrics.gridColumns(WindowClass.of(window));
  // the one tile (C86): only the column count changes with the width
  final tile = (content - (columns - 1) * photoGridGap) / columns;
  return (
    left: railRight + margin,
    content: content,
    tileW: tile,
    tileH: tile / photoGridTileAspect,
  );
}

Future<void> _open(
  WidgetTester tester,
  Size size, {
  PostRepository? posts,
}) async {
  useWindow(tester, size);
  await pumpBootedApp(
    tester,
    reducedMotion: true,
    authRepository: AuthRepositoryFake(
      initialSession: AuthRepositoryFake.seedSession,
    ),
    postRepository: posts,
  );
  routerOf(tester).go('/discover');
  await tester.pumpAndSettle();
}

/// The first picture tile. Where the rows above the grid end under the fold
/// (the rail, two 60 high rows and the Near You list fill 744 px of
/// landscape height), the page scrolls the tile into view as a person does.
Future<Finder> _firstTile(WidgetTester tester) async {
  final tiles = find.byType(ReelGridTile);
  for (var i = 0; i < 20 && tiles.evaluate().isEmpty; i++) {
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -100));
    await tester.pumpAndSettle();
  }
  expect(tiles, findsWidgets, reason: 'the grid never scrolled into view');
  return tiles.first;
}

void main() {
  for (final window in _windows) {
    // The test platform draws the docked Android rail.
    final frame = (
      window: window,
      page: _pageOf(window, AdaptiveMetrics.railClearAndroid),
    );
    final name = '${frame.window.width.toInt()}x${frame.window.height.toInt()}';
    group('Discover at $name', () {
      testWidgets('tiles, rail and search fill the page', (
        tester,
      ) async {
        await _open(tester, frame.window);
        expect(find.byType(AppSideRail), findsOneWidget);
        expect(find.byType(AppTabBar), findsNothing);
        final field = tester.getRect(find.byType(SearchField));
        expect(field.width, closeTo(frame.page.content, 0.5));
        expect(field.left, closeTo(frame.page.left, 1));
        final first = await _firstTile(tester);
        final tile = tester.getRect(first);
        expect(tile.left, closeTo(frame.page.left, 0.5));
        expect(tile.width, closeTo(frame.page.tileW, 0.5));
        expect(tile.height, closeTo(frame.page.tileH, 0.5));
        final photo = tester.getSize(
          find
              .descendant(
                of: first,
                matching: find.byType(AppPhoto),
              )
              .first,
        );
        expect(photo.width, closeTo(frame.page.tileW, 0.5));
        expect(photo.height, closeTo(frame.page.tileH, 0.5));
        expect(tester.takeException(), isNull);
      });

      testWidgets('scrolls to the end and back by drag, fling and scroll', (
        tester,
      ) async {
        await _open(tester, frame.window);
        final scrollable = find
            .descendant(
              of: find.byType(CustomScrollView),
              matching: find.byType(Scrollable),
            )
            .first;
        final position = tester.state<ScrollableState>(scrollable).position;
        // The rows above the grid fill the first screen: the page takes the
        // drag, not a tile.
        final scroller = find.byType(CustomScrollView);
        await tester.drag(scroller, const Offset(0, -300));
        await tester.pump();
        expect(position.pixels, greaterThan(250));
        await tester.fling(scroller, const Offset(0, -600), 3000);
        await tester.pumpAndSettle();
        expect(position.pixels, greaterThan(500));
        await tester.scrollUntilVisible(
          find.byType(ReelGridTile).last,
          300,
          scrollable: scrollable,
        );
        await tester.pumpAndSettle();
        expect(position.pixels, closeTo(position.maxScrollExtent, 1));
        for (var i = 0; i < 8 && position.pixels > 0; i++) {
          await tester.fling(scroller, const Offset(0, 900), 3000);
          await tester.pumpAndSettle();
        }
        expect(position.pixels, 0);
        expect(tester.takeException(), isNull);
      });

      testWidgets('the Runways rail swipes both ways', (tester) async {
        await _open(tester, frame.window);
        final rail = find.text('Runways and Events');
        expect(rail, findsOneWidget);
        final tile = find.descendant(
          of: find
              .byWidgetPredicate(
                (widget) =>
                    widget is ListView &&
                    widget.scrollDirection == Axis.horizontal,
              )
              .at(1),
          matching: find.byType(Scrollable),
        );
        final position = tester.state<ScrollableState>(tile).position;
        expect(position.axis, Axis.horizontal);
        await tester.fling(tile, const Offset(-300, 0), 2000);
        await tester.pumpAndSettle();
        final moved = position.pixels;
        if (position.maxScrollExtent > 0) {
          expect(moved, greaterThan(0));
          await tester.fling(tile, const Offset(300, 0), 2000);
          await tester.pumpAndSettle();
          expect(position.pixels, 0);
        }
        expect(tester.takeException(), isNull);
      });

      testWidgets('a pull from the top refreshes and settles', (tester) async {
        await _open(tester, frame.window);
        await tester.fling(
          find.byType(CustomScrollView),
          const Offset(0, 400),
          1000,
        );
        await tester.pumpAndSettle();
        await _firstTile(tester);
        expect(find.byType(ReelGridTile), findsWidgets);
        expect(tester.takeException(), isNull);
      });

      testWidgets('a tap on a tile opens the post and Back returns', (
        tester,
      ) async {
        await _open(tester, frame.window);
        final first = await _firstTile(tester);
        await tester.ensureVisible(first);
        await tester.pumpAndSettle();
        await tester.tap(first);
        await tester.pumpAndSettle();
        expect(find.byType(PostDetailScreen), findsOneWidget);
        routerOf(tester).pop();
        await tester.pumpAndSettle();
        await _firstTile(tester);
        expect(find.byType(ReelGridTile), findsWidgets);
      });

      testWidgets('a long press peeks and lets go', (tester) async {
        await _open(tester, frame.window);
        final tile = await _firstTile(tester);
        final gesture = await tester.startGesture(tester.getCenter(tile));
        await tester.pump(kLongPressTimeout + const Duration(milliseconds: 50));
        await tester.pump(const Duration(milliseconds: 200));
        await gesture.up();
        await tester.pumpAndSettle();
        expect(find.byType(PostDetailScreen), findsNothing);
      });

      testWidgets('chips scroll and tap; search shows the result tabs', (
        tester,
      ) async {
        await _open(tester, frame.window);
        await tester.tap(find.text('Women'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Women'));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField), 'bridal');
        await tester.testTextInput.receiveAction(TextInputAction.search);
        await tester.pumpAndSettle();
        expect(find.text('Designers'), findsWidgets);
        for (final label in <String>['Looks', 'Designers', 'Reels', 'Live']) {
          final chip = find.widgetWithText(AppChip, label).first;
          await tester.ensureVisible(chip);
          await tester.pumpAndSettle();
          await tester.tap(chip);
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull, reason: label);
        }
        await tester.tap(find.bySemanticsLabel('Clear Search'));
        await tester.pumpAndSettle();
        expect(find.text('Runways and Events'), findsOneWidget);
      });

      testWidgets('the filter sheet is a centred card, drags and closes', (
        tester,
      ) async {
        await _open(tester, frame.window);
        await tester.tap(find.bySemanticsLabel('Filter'));
        await tester.pumpAndSettle();
        final title = tester.getCenter(find.text('Filters'));
        expect(title.dx, closeTo(frame.window.width / 2, 2));
        await tester.drag(find.text('Filters'), const Offset(0, -80));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Ankara').last);
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('Show Results'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Show Results'));
        await tester.pumpAndSettle();
        expect(find.text('Filters'), findsNothing);
        expect(tester.takeException(), isNull);
      });

      testWidgets('the error state shows the search field alone, centred', (
        tester,
      ) async {
        await _open(tester, frame.window, posts: _FailingPosts());
        final message = find.byType(StateMessage);
        expect(message, findsOneWidget);
        expect(find.byType(AppChip), findsNothing);
        final field = tester.getRect(find.byType(SearchField));
        final middle = (field.bottom + 4 + frame.window.height) / 2 - 48;
        expect(tester.getCenter(message).dy, closeTo(middle, 2));
        // Centred in the page beside the rail (C84).
        expect(
          tester.getCenter(message).dx,
          closeTo(
            (AdaptiveMetrics.railClearAndroid + frame.window.width) / 2,
            1,
          ),
        );
        await tester.tap(find.text('Try Again'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      });
    });
  }
}
