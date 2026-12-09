import 'package:apparule/src/core/ui/adaptive/split_panes.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/core/ui/conversation_row.dart';
import 'package:apparule/src/core/ui/feed_post.dart';
import 'package:apparule/src/core/ui/reel_player.dart';
import 'package:apparule/src/core/ui/sheet.dart' show sheetCardWidth;
import 'package:apparule/src/features/auth/data/auth_repository_fake.dart';
import 'package:apparule/src/features/body/presentation/your_body_screen.dart';
import 'package:apparule/src/features/feed/presentation/comments_screen.dart';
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
        testWidgets('messages: panes on every iPad, the newest thread open', (
          tester,
        ) async {
          await _open(tester, size.size, '/messages', scale: scale);
          expect(
            find.byType(SplitPanes),
            phone ? findsNothing : findsOneWidget,
          );
          // The newest thread is open beside the list, so the detail pane is
          // never empty (C84).
          expect(
            find.byType(ChatScreen),
            phone ? findsNothing : findsOneWidget,
          );
          await tester.tap(find.byType(ConversationRow).at(1));
          await tester.pumpAndSettle();
          expect(find.byType(ChatScreen), findsOneWidget);
          expect(tester.takeException(), isNull);
          if (phone) {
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
        });

        testWidgets('messages: a thread route opens the panes', (tester) async {
          await _open(tester, size.size, '/messages/conv-obi', scale: scale);
          expect(find.byType(ChatScreen), findsOneWidget);
          expect(
            find.byType(MessagesSplit),
            phone ? findsNothing : findsOneWidget,
          );
          expect(
            find.byType(ConversationRow),
            phone ? findsNothing : findsWidgets,
          );
        });

        testWidgets('post: media beside details and comments', (tester) async {
          await _open(tester, size.size, _post, scale: scale);
          expect(
            find.byType(CommentsPanel),
            expanded ? findsOneWidget : findsNothing,
          );
          final media = find.byWidgetPredicate(
            (w) => w is FeedPost && w.part == FeedPostPart.media,
          );
          expect(media, expanded ? findsOneWidget : findsNothing);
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
            phone ? findsNothing : findsOneWidget,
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
            expect(box.width / box.height, closeTo(9 / 16, 0.01));
          }
          expect(
            find.byType(ReelCommentsSheet),
            expanded ? findsOneWidget : findsNothing,
          );
        });

        testWidgets('discover: three columns, four when expanded', (
          tester,
        ) async {
          await _open(tester, size.size, '/discover', scale: scale);
          final grids = find.byType(SliverGrid);
          expect(grids, findsWidgets);
          final grid = tester.widget<SliverGrid>(grids.first);
          final delegate =
              grid.gridDelegate as SliverGridDelegateWithFixedCrossAxisCount;
          expect(delegate.crossAxisCount, expanded ? 4 : 3);
        });

        testWidgets('vault: 3D body beside the measurements', (tester) async {
          await _open(tester, size.size, '/vault', scale: scale);
          expect(
            find.byType(YourBodyScreen),
            expanded ? findsOneWidget : findsNothing,
          );
        });

        testWidgets('home: one centred column', (tester) async {
          await _open(tester, size.size, '/', scale: scale);
          final post = find.byType(FeedPost);
          expect(post, findsWidgets);
          final width = tester.getSize(post.first).width;
          final column = phone
              ? size.size.width
              : AdaptiveMetrics.columnWidth(
                  size.size.width,
                  AdaptiveMetrics.railClearIos,
                );
          expect(width, closeTo(column, 1));
        });
      });
    }
  }
}
