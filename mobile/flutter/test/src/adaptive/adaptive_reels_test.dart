import 'package:apparule/src/core/ui/header.dart';
import 'package:apparule/src/core/ui/icon_button.dart';
import 'package:apparule/src/core/ui/reel_player.dart';
import 'package:apparule/src/core/ui/side_rail.dart';
import 'package:apparule/src/core/ui/sound_toggle.dart';
import 'package:apparule/src/features/auth/data/auth_repository_fake.dart';
import 'package:apparule/src/features/reels/presentation/reel_comments_sheet.dart';
import 'package:apparule/src/features/reels/presentation/reels_screen.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/boot_app.dart';
import 'adaptive_helpers.dart';

Future<void> _open(WidgetTester tester, Size size) async {
  useWindow(tester, size);
  await pumpBootedApp(
    tester,
    authRepository: AuthRepositoryFake(
      initialSession: AuthRepositoryFake.seedSession,
    ),
    preferences: <String, Object>{'capture_guide_seen': true},
    settle: false,
  );
  routerOf(tester).go('/reels');
  await _settle(tester);
  expect(tester.takeException(), isNull);
}

/// A playing reel never settles, so pump a fixed span.
Future<void> _settle(WidgetTester tester, {int ms = 1600}) async {
  for (var i = 0; i < ms / 200; i++) {
    await tester.pump(const Duration(milliseconds: 200));
  }
}

PageController _pages(WidgetTester tester) =>
    tester.widget<PageView>(find.byType(PageView).first).controller!;

void main() {
  for (final size in adaptiveSizes.where((s) => s.size.width >= 600)) {
    final name = size.name;
    final expanded = size.size.width >= 840;
    group('reels at $name', () {
      testWidgets('the player card and comments panel sit as Figma', (
        tester,
      ) async {
        await _open(tester, size.size);
        final player = tester.getRect(find.byType(ReelPlayer).first);
        // C84: the player and the panel fill the region beside the rail to
        // the page margin; in portrait a 9:16 clip covers a player up to
        // 12% wider than 9:16.
        const clear = 95.0;
        final margin = size.size.width >= 840 ? 40.0 : 32.0;
        final aspect = player.width / player.height;
        expect(player.top, closeTo(playerInset(size.size.height), 2));
        if (expanded) {
          if (size.size.width > size.size.height) {
            expect(aspect, closeTo(9 / 16, 0.003));
          } else {
            // A tall window: the player runs the full height beside a 380
            // panel and the clip covers it.
            expect(
              player.height,
              closeTo(size.size.height - 2 * playerInset(size.size.height), 2),
            );
          }
          expect(player.left, closeTo(clear + 16, 2));
          final panel = tester.getRect(find.byType(ReelCommentsSheet));
          expect(panel.height, closeTo(player.height, 1));
          expect(panel.top, closeTo(player.top, 1));
          expect(panel.left - player.right, closeTo(24, 1));
          expect(panel.right, closeTo(size.size.width - margin + 16, 2));
        } else {
          expect(aspect, inInclusiveRange(9 / 16 - 0.003, 9 / 16 * 1.12));
          expect(find.byType(ReelCommentsSheet), findsNothing);
          // Centred in the room right of the rail, to the page margin.
          expect(player.center.dx, closeTo((clear + size.size.width) / 2, 1.5));
          expect(size.size.width - player.right, lessThanOrEqualTo(margin));
        }
      });

      testWidgets('the header has the tabs and no plus or dead filter', (
        tester,
      ) async {
        await _open(tester, size.size);
        expect(find.byType(AppSideRail), findsOneWidget);
        final buttons = find.descendant(
          of: find.byType(AppHeader),
          matching: find.byType(AppIconButton),
        );
        expect(buttons, findsNothing);
        expect(find.text('Following'), findsOneWidget);
        final header = tester.getRect(find.byType(AppHeader));
        final card = tester.getRect(find.byType(ReelPlayer).first);
        expect(header.top - card.top, closeTo(12, 1));
      });

      testWidgets('swipe up and down moves between reels, a short drag '
          'springs back', (tester) async {
        await _open(tester, size.size);
        final pages = _pages(tester);
        expect(pages.page, 0);
        final at = tester.getCenter(find.byType(ReelPlayer).first);
        await tester.drag(find.byType(ReelPlayer).first, const Offset(0, -80));
        await _settle(tester, ms: 800);
        expect(pages.page, 0, reason: 'a short drag springs back');
        await tester.fling(
          find.byType(ReelPlayer).first,
          const Offset(0, -400),
          1500,
        );
        await _settle(tester, ms: 1200);
        expect(pages.page, 1, reason: 'swipe up opens the next reel');
        expect(
          tester.getCenter(find.byType(ReelPlayer).first).dx,
          closeTo(at.dx, 1),
        );
        await tester.fling(
          find.byType(ReelPlayer).first,
          const Offset(0, 400),
          1500,
        );
        await _settle(tester, ms: 1200);
        expect(pages.page, 0, reason: 'swipe down goes back');
        await tester.fling(
          find.byType(ReelPlayer).first,
          const Offset(300, 0),
          1500,
        );
        await _settle(tester, ms: 600);
        expect(pages.page, 0, reason: 'a sideways swipe does nothing');
        expect(tester.takeException(), isNull);
      });

      testWidgets('taps: tabs, sound, double tap likes, hold pauses', (
        tester,
      ) async {
        await _open(tester, size.size);
        await tester.tap(find.text('Following'));
        await _settle(tester, ms: 1000);
        expect(_pages(tester).page, 0);
        await tester.tap(find.text('Reels').first);
        await _settle(tester, ms: 1000);
        final sound = find.byType(SoundToggle).first;
        final before = tester.widget<SoundToggle>(sound).muted;
        await tester.tap(sound);
        await tester.pump();
        expect(tester.widget<SoundToggle>(sound).muted, !before);
        // Tap on the video toggles sound too.
        final video = tester.getTopLeft(find.byType(ReelPlayer).first);
        await tester.tapAt(video + const Offset(60, 400));
        await _settle(tester, ms: 600);
        expect(tester.widget<SoundToggle>(sound).muted, before);
        // Double tap likes.
        final liked = tester.widget<ReelPlayer>(find.byType(ReelPlayer).first);
        expect(liked.liked, isFalse);
        await tester.tapAt(video + const Offset(60, 400));
        await tester.pump(const Duration(milliseconds: 60));
        await tester.tapAt(video + const Offset(60, 400));
        await _settle(tester, ms: 800);
        expect(
          tester.widget<ReelPlayer>(find.byType(ReelPlayer).first).liked,
          isTrue,
        );
        // Hold pauses, release plays.
        final hold = await tester.startGesture(video + const Offset(60, 300));
        await tester.pump(const Duration(milliseconds: 700));
        expect(
          tester.widget<ReelPlayer>(find.byType(ReelPlayer).first).paused,
          isTrue,
        );
        await hold.up();
        await tester.pump(const Duration(milliseconds: 200));
        expect(
          tester.widget<ReelPlayer>(find.byType(ReelPlayer).first).paused,
          isFalse,
        );
        expect(tester.takeException(), isNull);
      });

      testWidgets('the comment button opens the comments and the scrim closes '
          'the card', (tester) async {
        await _open(tester, size.size);
        final handle = tester.ensureSemantics();
        final comment = find.bySemanticsLabel('Comment').first;
        if (expanded) {
          expect(find.byType(ReelCommentsSheet), findsOneWidget);
          await tester.tap(comment);
          await _settle(tester, ms: 600);
          expect(find.byType(ReelCommentsSheet), findsNothing);
          final alone = tester.getRect(find.byType(ReelPlayer).first);
          expect(alone.center.dx, greaterThan(size.size.width / 2 - 2));
          await tester.tap(comment);
          await _settle(tester, ms: 600);
          expect(find.byType(ReelCommentsSheet), findsOneWidget);
        } else {
          await tester.tap(comment);
          await _settle(tester, ms: 900);
          final sheet = find.byType(ReelCommentsSheet);
          expect(sheet, findsOneWidget);
          final rect = tester.getRect(
            find.descendant(of: sheet, matching: find.byType(ClipRRect)).first,
          );
          expect(rect.width, lessThanOrEqualTo(600));
          expect(rect.center.dx, closeTo(size.size.width / 2, 2));
          expect(rect.height, lessThanOrEqualTo(605));
          // Drag the title row down: a short drag springs back, a long one
          // closes the card.
          final title = find.text('Comments');
          await tester.drag(title, const Offset(0, 40));
          await _settle(tester, ms: 600);
          expect(find.byType(ReelCommentsSheet), findsOneWidget);
          await tester.fling(title, const Offset(0, 400), 1500);
          await _settle(tester, ms: 900);
          expect(find.byType(ReelCommentsSheet), findsNothing);
          // Open again and tap the scrim over the rail's side.
          await tester.tap(find.bySemanticsLabel('Comment').first);
          await _settle(tester, ms: 900);
          expect(find.byType(ReelCommentsSheet), findsOneWidget);
          await tester.tapAt(const Offset(8, 8));
          await _settle(tester, ms: 900);
          expect(find.byType(ReelCommentsSheet), findsNothing);
        }
        handle.dispose();
        expect(tester.takeException(), isNull);
      });

      testWidgets('comments: scroll to the end and back, react, type, send', (
        tester,
      ) async {
        await _open(tester, size.size);
        final handle = tester.ensureSemantics();
        if (!expanded) {
          await tester.tap(find.bySemanticsLabel('Comment').first);
          await _settle(tester, ms: 900);
        }
        final sheet = find.byType(ReelCommentsSheet);
        expect(sheet, findsOneWidget);
        final list = find.descendant(
          of: sheet,
          matching: find.byType(Scrollable),
        );
        await tester.drag(list.first, const Offset(0, -600));
        await tester.pump(const Duration(milliseconds: 400));
        await tester.drag(list.first, const Offset(0, 600));
        await tester.pump(const Duration(milliseconds: 400));
        await tester.tap(find.text('🔥'));
        await tester.pump();
        final field = find.descendant(
          of: sheet,
          matching: find.byType(EditableText),
        );
        expect(field, findsOneWidget);
        expect(tester.widget<EditableText>(field).controller.text, '🔥');
        await tester.enterText(field, 'Love this look');
        await tester.pump();
        await tester.tap(find.bySemanticsLabel('Send'));
        await tester.pump(const Duration(milliseconds: 300));
        await tester.scrollUntilVisible(
          find.text('Love this look', findRichText: true),
          300,
          scrollable: list.first,
          maxScrolls: 200,
        );
        expect(find.text('Love this look', findRichText: true), findsOneWidget);
        handle.dispose();
        expect(tester.takeException(), isNull);
      });
    });
  }
}
