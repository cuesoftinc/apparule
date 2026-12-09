import 'package:apparule/src/core/ui/adaptive/split_panes.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/core/ui/conversation_row.dart';
import 'package:apparule/src/core/ui/feed_post.dart';
import 'package:apparule/src/core/ui/header.dart';
import 'package:apparule/src/core/ui/reel_grid_tile.dart';
import 'package:apparule/src/core/ui/reel_player.dart';
import 'package:apparule/src/core/ui/sheet.dart' show sheetCardWidth;
import 'package:apparule/src/core/ui/side_rail.dart';
import 'package:apparule/src/features/auth/data/auth_repository_fake.dart';
import 'package:apparule/src/features/body/presentation/your_body_screen.dart';
import 'package:apparule/src/features/feed/presentation/comments_screen.dart';
import 'package:apparule/src/features/feed/presentation/feed_page_layout.dart';
import 'package:apparule/src/features/feed/presentation/home_side_column.dart';
import 'package:apparule/src/features/messaging/presentation/chat_screen.dart';
import 'package:apparule/src/features/messaging/presentation/messages_split.dart';
import 'package:apparule/src/features/profile/presentation/account_data_screen.dart';
import 'package:apparule/src/features/profile/presentation/notifications_split.dart';
import 'package:apparule/src/features/profile/presentation/settings_split.dart';
import 'package:apparule/src/features/reels/presentation/reel_comments_sheet.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/boot_app.dart';
import 'adaptive_helpers.dart';

const String _post = '/post/post-iyabo-agbada-royal';

/// The rail's right edge, where a region page starts.
double _railRight(WidgetTester tester) =>
    tester.getRect(find.byType(AppSideRail)).right;

Future<void> _open(
  WidgetTester tester,
  Size size,
  String path, {
  double scale = 1,
  bool reel = false,
}) async {
  useWindow(tester, size, textScale: scale);
  await pumpBootedApp(
    tester,
    reducedMotion: true,
    authRepository: AuthRepositoryFake(
      initialSession: AuthRepositoryFake.seedSession,
    ),
    preferences: <String, Object>{'capture_guide_seen': true},
  );
  routerOf(tester).go(path);
  if (reel) {
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 500));
    }
  } else {
    await tester.pumpAndSettle();
  }
  expect(tester.takeException(), isNull);
}

void main() {
  for (final size in adaptiveSizes) {
    final phone = size.size.width < 600;
    final expanded = size.size.width >= 840;
    final name = size.name;

    for (final scale in <double>[1, 2]) {
      group('$name at ${scale}x text', () {
        testWidgets(
          'messages: panes from 840, the newest thread open; below it one page',
          (tester) async {
            await _open(tester, size.size, '/messages', scale: scale);
            expect(
              find.byType(SplitPanes),
              expanded ? findsOneWidget : findsNothing,
            );
            // The newest thread is open beside the list, so the detail pane is
            // never empty (C84).
            expect(
              find.byType(ChatScreen),
              expanded ? findsOneWidget : findsNothing,
            );
            await tester.tap(find.byType(ConversationRow).at(1));
            await tester.pumpAndSettle();
            expect(find.byType(ChatScreen), findsOneWidget);
            expect(tester.takeException(), isNull);
            if (!expanded) {
              expect(find.byType(ConversationRow), findsNothing);
            } else {
              expect(find.byType(ConversationRow), findsWidgets);
              final list = tester.getSize(find.byType(ConversationRow).first);
              expect(
                list.width,
                greaterThanOrEqualTo(kPaneMin - 1),
                reason: 'list pane width',
              );
            }
          },
        );

        testWidgets('messages: a thread route opens the panes from 840 only', (
          tester,
        ) async {
          await _open(tester, size.size, '/messages/conv-obi', scale: scale);
          expect(find.byType(ChatScreen), findsOneWidget);
          expect(
            find.byType(MessagesSplit),
            expanded ? findsOneWidget : findsNothing,
          );
          expect(
            find.byType(ConversationRow),
            expanded ? findsWidgets : findsNothing,
          );
        });

        testWidgets('post: media beside details and comments', (tester) async {
          await _open(tester, size.size, _post, scale: scale);
          // C84: every iPad window shows the media and the details with the
          // comments on the page (in portrait under them, in the page's one
          // scroll); the phone keeps its single card.
          if (!phone && find.byType(CommentsPanel).evaluate().isEmpty) {
            await tester.dragUntilVisible(
              find.byType(CommentsPanel),
              find.byType(Scrollable).first,
              const Offset(0, -300),
            );
          }
          expect(
            find.byType(CommentsPanel),
            phone ? findsNothing : findsOneWidget,
          );
          final media = find.byWidgetPredicate(
            (w) => w is FeedPost && w.part == FeedPostPart.media,
          );
          expect(media, phone ? findsNothing : findsOneWidget);
        });

        testWidgets('post: comments open as a card', (tester) async {
          await _open(tester, size.size, '$_post/comments', scale: scale);
          final sheet = find.byType(CommentsPanel);
          expect(sheet, findsWidgets);
          final width = tester.getSize(sheet.last).width;
          if (phone) {
            expect(width, size.size.width);
          } else {
            expect(width, lessThanOrEqualTo(sheetCardWidth(size.size)));
          }
        });

        testWidgets('settings: card, panes or the phone list', (tester) async {
          await _open(tester, size.size, '/settings', scale: scale);
          expect(
            find.byType(SettingsSplit),
            expanded ? findsOneWidget : findsNothing,
          );
          if (expanded) {
            expect(find.byType(AccountDataScreen), findsOneWidget);
          }
        });

        testWidgets('settings: a sub page route opens the panes', (
          tester,
        ) async {
          await _open(tester, size.size, '/settings/account', scale: scale);
          expect(find.byType(AccountDataScreen), findsOneWidget);
          expect(
            find.byType(SettingsSplit),
            expanded ? findsOneWidget : findsNothing,
          );
        });

        testWidgets('profile: header beside the looks', (tester) async {
          await _open(tester, size.size, '/profile', scale: scale);
          expect(
            find.byType(SplitPanes),
            expanded ? findsOneWidget : findsNothing,
          );
        });

        testWidgets('notifications: list beside the open post', (tester) async {
          await _open(tester, size.size, '/notifications', scale: scale);
          expect(
            find.byType(NotificationsSplit),
            expanded ? findsOneWidget : findsNothing,
          );
        });

        testWidgets('reels: rounded 9:16 player, panel on expanded', (
          tester,
        ) async {
          await _open(tester, size.size, '/reels', scale: scale, reel: true);
          final player = find.byType(ReelPlayer).first;
          final box = tester.getSize(player);
          if (phone) {
            expect(box.width, size.size.width);
          } else {
            // A 9:16 clip covers a player up to 12% wider in portrait.
            expect(
              box.width / box.height,
              inInclusiveRange(9 / 16 - 0.01, 9 / 16 * 1.12 + 0.01),
            );
          }
          expect(
            find.byType(ReelCommentsSheet),
            expanded ? findsOneWidget : findsNothing,
          );
        });

        testWidgets('discover: as many columns as the page takes', (
          tester,
        ) async {
          await _open(tester, size.size, '/discover', scale: scale);
          final grids = find.byType(SliverGrid);
          expect(grids, findsWidgets);
          final grid = tester.widget<SliverGrid>(grids.first);
          final delegate =
              grid.gridDelegate as SliverGridDelegateWithFixedCrossAxisCount;
          expect(
            delegate.crossAxisCount,
            photoGridColumns(
              size.size.width -
                  (phone
                      ? 0
                      : _railRight(tester) +
                            2 * AdaptiveMetrics.pageMargin(size.size.width)),
            ),
          );
        });

        testWidgets('vault: 3D body beside the measurements', (tester) async {
          await _open(tester, size.size, '/vault', scale: scale);
          expect(
            find.byType(YourBodyScreen),
            expanded ? findsOneWidget : findsNothing,
          );
          // One back in the window: beside the 3D body it is the body
          // pane's, at the page's start. The stage's Back angle is no back.
          final back = find.descendant(
            of: find.byType(AppHeader),
            matching: find.bySemanticsLabel('Back'),
          );
          expect(back, findsOneWidget);
          if (expanded) {
            expect(
              find.descendant(of: find.byType(YourBodyScreen), matching: back),
              findsOneWidget,
            );
          }
        });

        testWidgets('home: one feed column at the web card width', (
          tester,
        ) async {
          await _open(tester, size.size, '/', scale: scale);
          final posts = find.byType(FeedPost);
          expect(posts, findsWidgets);
          final width = tester.getSize(posts.first).width;
          if (phone) {
            expect(width, closeTo(size.size.width, 1));
            return;
          }
          final region = size.size.width - _railRight(tester);
          final columns = FeedPageLayout.homeColumns(
            windowWidth: size.size.width,
            region: region,
          );
          expect(width, closeTo(columns.feed, 1));
          // One column: every card in view starts at the same x.
          final lefts = <double>{
            for (final card in posts.evaluate())
              tester.getTopLeft(find.byWidget(card.widget)).dx.roundToDouble(),
          };
          expect(lefts, hasLength(1));
          expect(lefts.single, closeTo(_railRight(tester) + columns.left, 1));
          // The side column stands beside the feed from 1024 only.
          expect(
            find.byType(HomeSideColumn),
            size.size.width >= FeedPageLayout.sideFrom
                ? findsOneWidget
                : findsNothing,
          );
        });
      });
    }
  }
}
