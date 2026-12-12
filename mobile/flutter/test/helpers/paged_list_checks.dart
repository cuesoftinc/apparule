import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

/// What a paged list read: the cursor of every page asked for, and a switch
/// that makes the next page after the first fail.
class PageProbe {
  final List<String?> cursors = <String?>[];
  bool failNext = false;

  int get firstPageReads => cursors.where((c) => c == null).length;

  /// Records a read; throws on a later page while [failNext] is set.
  void read(String? cursor) {
    cursors.add(cursor);
    if (cursor != null && failNext) throw StateError('offline');
  }
}

/// A row anywhere in what the list has built, on screen or not.
Finder _row(String text) => find.text(text, skipOffstage: false);

final Finder _vertical = find
    .byWidgetPredicate((w) => w is Scrollable && w.axis == Axis.vertical)
    .first;

/// Drags the list up until [target] is built, then brings it on screen.
Future<void> _scrollTo(WidgetTester tester, Finder target) async {
  for (var i = 0; i < 200 && target.evaluate().isEmpty; i++) {
    await tester.drag(_vertical, const Offset(0, -500));
    await tester.pump();
  }
  await tester.ensureVisible(target);
  await tester.pump();
}

/// The four checks every paged list owes: it loads the first page, appends
/// the next near the end without a repeat, offers Try Again when a page
/// fails, and a pull re-reads page one. [open] shows the list over a source
/// of [total] rows in pages of 20; [row] is the text of row `i`. A list in a
/// sheet has no pull to refresh and says so with [pullToRefresh].
void pagedListTests(
  String name, {
  required Future<PageProbe> Function(WidgetTester tester) open,
  required String Function(int index) row,
  int total = 45,
  bool pullToRefresh = true,
}) {
  group('$name pages', () {
    testWidgets('loads the first page only', (tester) async {
      final probe = await open(tester);
      expect(probe.cursors.first, isNull);
      expect(probe.firstPageReads, 1);
      expect(_row(row(0)), findsOneWidget);
      expect(_row(row(total - 1)), findsNothing);
    });

    testWidgets('appends the next pages near the end with no repeat', (
      tester,
    ) async {
      final probe = await open(tester);
      await _scrollTo(tester, _row(row(total - 1)));
      await tester.pump();
      expect(probe.cursors, <String?>[null, '20', '40']);
      expect(_row(row(total - 1)), findsOneWidget);
      expect(find.text('Try Again'), findsNothing);
    });

    testWidgets('a failed page offers Try Again and retries', (tester) async {
      final probe = await open(tester);
      probe.failNext = true;
      await _scrollTo(tester, find.text('Try Again'));
      final failed = probe.cursors.last;
      expect(failed, isNotNull);
      probe.failNext = false;
      await tester.tap(find.text('Try Again'));
      await tester.pump();
      await _scrollTo(tester, _row(row(total - 1)));
      expect(probe.cursors.where((c) => c == failed), hasLength(2));
      expect(_row(row(total - 1)), findsOneWidget);
      expect(find.text('Try Again'), findsNothing);
    });

    testWidgets(
      'a pull to refresh reads page one again',
      skip: !pullToRefresh,
      (
        tester,
      ) async {
        final probe = await open(tester);
        await tester.fling(_vertical, const Offset(0, 400), 1000);
        await tester.pumpAndSettle();
        expect(probe.firstPageReads, 2);
        expect(_row(row(0)), findsOneWidget);
      },
    );
  });
}
