import 'package:apparule/src/core/ui/adaptive/split_panes.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/core/ui/notification_row.dart';
import 'package:apparule/src/features/auth/data/auth_repository_fake.dart';
import 'package:apparule/src/features/feed/presentation/post_detail_screen.dart';
import 'package:apparule/src/features/profile/presentation/notifications_split.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/boot_app.dart';
import 'adaptive_helpers.dart';

/// The windows that hold the list beside the post (840 and up).
const List<Size> _windows = <Size>[Size(1133, 744), Size(1194, 834)];

/// The medium windows: one page at a time, the list alone.
const List<Size> _mediumWindows = <Size>[Size(744, 1133), Size(834, 1194)];

Future<void> _open(WidgetTester tester, Size size) async {
  useWindow(tester, size);
  await pumpBootedApp(
    tester,
    reducedMotion: true,
    authRepository: AuthRepositoryFake(
      initialSession: AuthRepositoryFake.seedSession,
    ),
    preferences: <String, Object>{'capture_guide_seen': true},
  );
  routerOf(tester).go('/notifications');
  await tester.pumpAndSettle();
  expect(tester.takeException(), isNull);
}

Iterable<NotificationRow> _rows(WidgetTester tester) =>
    tester.widgetList<NotificationRow>(find.byType(NotificationRow));

Finder _selected() => find.byWidgetPredicate(
  (w) => w is NotificationRow && w.selected,
  description: 'the selected notification row',
);

void main() {
  for (final size in _mediumWindows) {
    final name = '${size.width.toInt()}x${size.height.toInt()}';
    testWidgets('iPad notifications at $name: the list alone, no panes', (
      tester,
    ) async {
      await _open(tester, size);
      expect(find.byType(NotificationsSplit), findsNothing);
      expect(find.byType(NotificationRow), findsWidgets);
      expect(tester.takeException(), isNull);
    });
  }
  for (final size in _windows) {
    final name = '${size.width.toInt()}x${size.height.toInt()}';
    group('iPad notifications at $name', () {
      testWidgets('the list sits in its pane beside the post', (tester) async {
        await _open(tester, size);
        final first = tester.getRect(find.byType(NotificationRow).first);
        // Android's docked rail in tests: the panes start at the split start
        // on every iPad width, portrait included (C84).
        final room = panesWidth(size.width);
        expect(find.byType(NotificationsSplit), findsOneWidget);
        expect(first.left, AdaptiveMetrics.splitStart);
        expect(first.width, NotificationsSplit.listWidth(room));
        // The list gives the post its room on the narrowest iPad (C84).
        expect(first.width, greaterThanOrEqualTo(NotificationsSplit.listMin));
        expect(
          room - first.width,
          greaterThanOrEqualTo(NotificationsSplit.postMin),
        );
        expect(
          tester.widget<SplitPanes>(find.byType(SplitPanes)).divider,
          isFalse,
        );
      });

      testWidgets('dragging, flinging and scrolling to the end and back', (
        tester,
      ) async {
        await _open(tester, size);
        final scrollable = find.byType(Scrollable).first;
        final position = tester.state<ScrollableState>(scrollable).position;
        final area = tester.getRect(find.byType(NotificationRow).first);
        await tester.dragFrom(area.center, const Offset(0, -200));
        await tester.pump();
        expect(
          position.pixels,
          position.maxScrollExtent > 0 ? greaterThan(0) : 0,
        );
        await tester.flingFrom(area.center, const Offset(0, -600), 3000);
        await tester.pumpAndSettle();
        expect(position.pixels, closeTo(position.maxScrollExtent, 1));
        await tester.flingFrom(area.center, const Offset(0, 900), 3000);
        await tester.pumpAndSettle();
        expect(position.pixels, 0);
        expect(tester.takeException(), isNull);
      });

      testWidgets('swiping a row away clears it and the list closes up', (
        tester,
      ) async {
        await _open(tester, size);
        final before = _rows(tester).length;
        final victim = find.byType(NotificationRow).last;
        await tester.ensureVisible(victim);
        await tester.pumpAndSettle();
        await tester.drag(victim, const Offset(-400, 0));
        await tester.pumpAndSettle();
        expect(_rows(tester).length, lessThan(before));
        expect(tester.takeException(), isNull);
      });

      testWidgets('the first post row is open, another tap switches it', (
        tester,
      ) async {
        await _open(tester, size);
        expect(_selected(), findsOneWidget);
        final first = tester.getRect(_selected());
        expect(first.top, lessThan(size.height / 2));
        expect(find.text('Post'), findsOneWidget);
        // Notifications is a rail tab on an iPad: no Back on its list, and
        // the post beside it draws none either.
        expect(find.bySemanticsLabel('Back'), findsNothing);
        final posts = <Finder>[
          for (final text in <String>[
            'replied to your comment on Ankara bomber',
            'liked your comment on Night set',
          ])
            find.ancestor(
              of: find.textContaining(text),
              matching: find.byType(NotificationRow),
            ),
        ];
        final other = tester.widget<NotificationRow>(posts[0]).selected
            ? posts[1]
            : posts[0];
        await tester.ensureVisible(other);
        await tester.pumpAndSettle();
        expect(tester.widget<NotificationRow>(other).selected, isFalse);
        await tester.tap(other);
        await tester.pumpAndSettle();
        expect(tester.widget<NotificationRow>(other).selected, isTrue);
        expect(_selected(), findsOneWidget);
        expect(tester.getRect(_selected()).top, tester.getRect(other).top);
        expect(tester.takeException(), isNull);
      });

      testWidgets('the whole post shows on one screen, centred in its pane', (
        tester,
      ) async {
        await _open(tester, size);
        final room = panesWidth(size.width);
        final listWidth = NotificationsSplit.listWidth(room);
        final pane = Rect.fromLTWH(
          AdaptiveMetrics.splitStart + listWidth,
          0,
          room - listWidth,
          size.height,
        );
        final post = tester.getRect(find.byType(PostDetailScreen));
        expect(post.center.dx, closeTo(pane.center.dx, 1));
        expect(post.width, lessThanOrEqualTo(NotificationsSplit.postColumn));
        expect(
          post.width,
          greaterThanOrEqualTo(NotificationsSplit.postMin),
          reason: 'the action row stays on one line',
        );
        expect(
          post.width,
          lessThanOrEqualTo(
            NotificationsSplit.postWidth(pane.width, size.height),
          ),
        );
        // The picture, the actions and the caption stand above the fold.
        expect(
          tester.getRect(find.textContaining('View all').first).bottom,
          lessThanOrEqualTo(size.height),
        );
        final title = tester.getCenter(find.text('Post'));
        expect(title.dx, closeTo(pane.center.dx, 1));
      });
    });
  }
}
