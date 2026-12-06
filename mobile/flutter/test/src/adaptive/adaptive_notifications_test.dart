import 'package:apparule/src/core/ui/adaptive/split_panes.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/core/ui/notification_row.dart';
import 'package:apparule/src/features/auth/data/auth_repository_fake.dart';
import 'package:apparule/src/features/profile/presentation/notifications_split.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/boot_app.dart';
import 'adaptive_helpers.dart';

const List<Size> _windows = <Size>[
  Size(744, 1133),
  Size(834, 1194),
  Size(1133, 744),
  Size(1194, 834),
];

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
  for (final size in _windows) {
    final expanded = size.width >= 840;
    final name = '${size.width.toInt()}x${size.height.toInt()}';
    group('iPad notifications at $name', () {
      testWidgets('the list sits in the Figma column or pane', (tester) async {
        await _open(tester, size);
        final first = tester.getRect(find.byType(NotificationRow).first);
        if (expanded) {
          final room =
              size.width -
              AdaptiveMetrics.splitStart -
              AdaptiveMetrics.splitEndGap;
          expect(find.byType(NotificationsSplit), findsOneWidget);
          expect(first.left, AdaptiveMetrics.splitStart);
          expect(first.width, (room * NotificationsSplit.listShare).round());
          expect(
            tester.widget<SplitPanes>(find.byType(SplitPanes)).divider,
            isFalse,
          );
        } else {
          final column = AdaptiveMetrics.columnWidth(
            size.width,
            AdaptiveMetrics.railClearIos,
          );
          expect(find.byType(SplitPanes), findsNothing);
          expect(first.width, column);
          expect(first.center.dx, closeTo(size.width / 2, 0.5));
        }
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

      if (expanded) {
        testWidgets('the first post row is open, another tap switches it', (
          tester,
        ) async {
          await _open(tester, size);
          expect(_selected(), findsOneWidget);
          final first = tester.getRect(_selected());
          expect(first.top, lessThan(size.height / 2));
          expect(find.text('Post'), findsOneWidget);
          expect(find.bySemanticsLabel('Back').evaluate().length, 1);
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

        testWidgets('the post column is 344 wide, centred in its pane', (
          tester,
        ) async {
          await _open(tester, size);
          final room =
              size.width -
              AdaptiveMetrics.splitStart -
              AdaptiveMetrics.splitEndGap;
          final listWidth = (room * NotificationsSplit.listShare)
              .roundToDouble();
          final pane = Rect.fromLTWH(
            AdaptiveMetrics.splitStart + listWidth,
            0,
            room - listWidth,
            size.height,
          );
          final title = tester.getCenter(find.text('Post'));
          expect(title.dx, closeTo(pane.center.dx, 1));
        });
      }
    });
  }
}
