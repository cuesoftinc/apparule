import 'package:apparule/src/core/ui/media_action.dart';
import 'package:apparule/src/core/ui/sheet.dart' show sheetCardWidth;
import 'package:apparule/src/features/auth/data/auth_repository_fake.dart';
import 'package:apparule/src/features/feed/data/post_repository_fake.dart';
import 'package:apparule/src/features/feed/presentation/comments_screen.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter/services.dart' show SystemChannels;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../helpers/boot_app.dart';
import '../../../../helpers/no_share_sheet.dart';
import '../../../adaptive/adaptive_helpers.dart';

/// Post Detail, the comments card and the share card on the iPad windows:
/// the cards centre on the whole window at the Figma size, and taps, scrolls,
/// drags and flings behave as they do on the phone.
void main() {
  const postId = 'post-iyabo-agbada-royal';
  const windows = <Size>[Size(744, 1133), Size(1133, 744), Size(834, 1194)];

  useNoShareSheet();
  final copied = <String>[];

  Future<void> boot(WidgetTester tester, Size size) async {
    copied.clear();
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied.add(
            (call.arguments as Map<Object?, Object?>)['text']! as String,
          );
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    useWindow(tester, size);
    await pumpBootedApp(
      tester,
      reducedMotion: true,
      authRepository: AuthRepositoryFake(
        initialSession: AuthRepositoryFake.seedSession,
      ),
      postRepository: PostRepositoryFake(),
    );
    routerOf(tester).go(const PostDetailRoute(id: postId).location);
    await tester.pumpAndSettle();
  }

  final shareButton = find
      .byWidgetPredicate(
        (widget) =>
            widget is MediaAction && widget.kind == MediaActionKind.share,
      )
      .first;

  Rect cardOf(WidgetTester tester, Finder inside) {
    final card = find
        .ancestor(of: inside, matching: find.byType(ClipRRect))
        .first;
    return tester.getRect(card);
  }

  for (final size in windows) {
    final name = '${size.width.toInt()}x${size.height.toInt()}';
    final landscape = size.width > size.height;
    group('Post Detail at $name', () {
      testWidgets('the post has no composer under it, the card has one', (
        tester,
      ) async {
        await boot(tester, size);
        expect(find.text('Add a comment…'), findsNothing);
        await tester.tap(find.textContaining('View all').first);
        await tester.pumpAndSettle();
        expect(find.text('Add a comment…'), findsOneWidget);
      });

      testWidgets('the post scrolls to its end and back, rail kept clear', (
        tester,
      ) async {
        await boot(tester, size);
        expect(find.text('Post'), findsWidgets);
        expect(tester.takeException(), isNull);
        final list = find.byType(Scrollable).first;
        await tester.fling(list, const Offset(0, -600), 2000);
        await tester.pumpAndSettle();
        await tester.fling(list, const Offset(0, 600), 2000);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      });

      testWidgets('the comments link opens a centred card, 553 high', (
        tester,
      ) async {
        await boot(tester, size);
        if (landscape) return;
        await tester.tap(find.textContaining('View all').first);
        await tester.pumpAndSettle();

        final title = find.descendant(
          of: find.byType(CommentsScreen),
          matching: find.text('Comments'),
        );
        expect(title, findsOneWidget);
        final rect = cardOf(tester, title);
        expect(rect.width, closeTo(sheetCardWidth(size), 0.5));
        expect(rect.center.dx, closeTo(size.width / 2, 0.5));
        expect(rect.height, closeTo(553.0.clamp(0, size.height - 64), 0.5));
        expect(rect.center.dy, closeTo(size.height / 2, 0.5));
      });

      testWidgets('a tap on the scrim closes the card', (tester) async {
        await boot(tester, size);
        if (landscape) return;
        await tester.tap(find.textContaining('View all').first);
        await tester.pumpAndSettle();
        await tester.tapAt(const Offset(8, 8));
        await tester.pumpAndSettle();
        expect(find.byType(CommentsScreen), findsNothing);
      });

      testWidgets('dragging the card down past 120 closes it', (tester) async {
        await boot(tester, size);
        if (landscape) return;
        await tester.tap(find.textContaining('View all').first);
        await tester.pumpAndSettle();
        final head = find.descendant(
          of: find.byType(CommentsScreen),
          matching: find.text('Comments'),
        );
        await tester.drag(head, const Offset(0, 200));
        await tester.pumpAndSettle();
        expect(find.byType(CommentsScreen), findsNothing);
      });

      testWidgets('the comment list scrolls inside the card', (tester) async {
        await boot(tester, size);
        if (landscape) return;
        await tester.tap(find.textContaining('View all').first);
        await tester.pumpAndSettle();
        final list = find.descendant(
          of: find.byType(CommentsScreen),
          matching: find.byType(Scrollable),
        );
        await tester.fling(list.first, const Offset(0, -300), 1500);
        await tester.pumpAndSettle();
        await tester.fling(list.first, const Offset(0, 300), 1500);
        await tester.pumpAndSettle();
        expect(find.byType(CommentsScreen), findsOneWidget);
        expect(tester.takeException(), isNull);
      });

      testWidgets('the share icon opens the Send To card', (tester) async {
        await boot(tester, size);
        await tester.tap(shareButton);
        await tester.pumpAndSettle();

        final title = find.text('Send To');
        expect(title, findsOneWidget);
        expect(find.text('Search people'), findsOneWidget);
        expect(find.text('Share Link'), findsOneWidget);
        expect(find.text('Report Post'), findsOneWidget);
        final rect = cardOf(tester, title);
        expect(rect.width, closeTo(sheetCardWidth(size), 0.5));
        expect(rect.center.dx, closeTo(size.width / 2, 0.5));
        expect(rect.center.dy, closeTo(size.height / 2, 0.5));
      });

      testWidgets('Share Link copies and closes the card', (tester) async {
        await boot(tester, size);
        await tester.tap(shareButton);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Share Link'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        expect(find.text('Send To'), findsNothing);
        expect(copied.single, contains('/p/$postId'));
        expect(find.byType(SnackBar), findsWidgets);
      });

      testWidgets('Report Post opens the report card and a tap off closes it', (
        tester,
      ) async {
        await boot(tester, size);
        await tester.tap(shareButton);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Report Post'));
        await tester.pumpAndSettle();
        expect(find.text('Report Post'), findsWidgets);
        await tester.tapAt(const Offset(8, 8));
        await tester.pumpAndSettle();
        expect(find.text('Report Post'), findsNothing);
      });

      testWidgets('the scrim covers the rail and a tap on it only closes', (
        tester,
      ) async {
        await boot(tester, size);
        await tester.tap(shareButton);
        await tester.pumpAndSettle();
        // The rail's Home item sits at about (59, size.height / 2 - 150).
        await tester.tapAt(Offset(59, size.height / 2 - 150));
        await tester.pumpAndSettle();
        expect(find.text('Send To'), findsNothing);
        expect(find.text('Post'), findsWidgets);
      });
    });
  }
}
