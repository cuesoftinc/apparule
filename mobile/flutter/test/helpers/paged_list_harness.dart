import 'package:apparule/src/core/paging/paged_state.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// What a fake repository serves a paged list from: [total] rows in pages of
/// 20, the cursors asked for, and a switch that fails the next page after the
/// first.
class PagedSource {
  PagedSource({this.total = 45});

  int total;

  /// The cursors the screen has asked for, in order (null: the first page).
  final List<String?> asked = <String?>[];

  /// Fails the next page that is not the first.
  bool failNextPage = false;

  /// Serves page [cursor] of [rows], recording the ask.
  Future<PagedPage<T>> serve<T>(List<T> rows, String? cursor) async {
    asked.add(cursor);
    if (cursor != null && failNextPage) {
      failNextPage = false;
      throw StateError('offline');
    }
    return pageOfList(rows, cursor);
  }

  int get firstPageReads => asked.where((c) => c == null).length;
}

/// A few frames, for futures that land in microtasks and for the spinner
/// footer, whose animation never settles.
Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

/// Drags the list up by [by] pixels at a time until [target] is on screen (or
/// gives up after [limit] drags).
Future<void> scrollUntil(
  WidgetTester tester,
  Finder target, {
  Finder? list,
  double by = 600,
  int limit = 40,
}) async {
  final scrollable = list ?? find.byType(Scrollable).first;
  for (var i = 0; i < limit && target.evaluate().isEmpty; i++) {
    await tester.drag(scrollable, Offset(0, -by));
    await settle(tester);
  }
}

/// Pulls the list down from its top, as a finger does, and lets it refresh.
Future<void> pullToRefresh(WidgetTester tester, {Finder? list}) async {
  final scrollable = list ?? find.byType(Scrollable).first;
  await tester.fling(scrollable, const Offset(0, 500), 1000);
  await settle(tester);
  await tester.pump(const Duration(seconds: 1));
  await settle(tester);
}

/// The four checks every paged list owes: it opens on the first page, a
/// scroll to the end appends the pages after it without a repeat, a failed
/// page shows Try Again and a retry brings it, and a pull re-reads page one.
/// `rowText` is the text row i shows; `open` pumps the screen on the source.
void pagedListTests({
  required String list,
  required PagedSource Function() newSource,
  required Future<void> Function(WidgetTester tester, PagedSource source) open,
  required String Function(int i) rowText,
  Finder? scrollable,
  bool pulls = true,
}) {
  Finder row(int i) => find.text(rowText(i));

  group('$list pages', () {
    testWidgets('opens on the first page only', (tester) async {
      final source = newSource();
      await open(tester, source);

      expect(row(0), findsOneWidget);
      expect(source.asked.first, isNull);
      expect(source.firstPageReads, 1);
      expect(row(44), findsNothing, reason: 'the last page is not read yet');
    });

    testWidgets('a scroll to the end appends the next pages once each', (
      tester,
    ) async {
      final source = newSource();
      await open(tester, source);

      await scrollUntil(tester, row(44), list: scrollable);

      expect(row(44), findsOneWidget);
      expect(source.asked, <String?>[null, '20', '40']);
      // Back up the list: no row is ever drawn twice.
      final list = scrollable ?? find.byType(Scrollable).first;
      for (var step = 0; step < 15 && row(0).evaluate().isEmpty; step++) {
        for (var i = 0; i < 45; i++) {
          expect(
            row(i).evaluate().length,
            lessThanOrEqualTo(1),
            reason: 'row $i drawn at most once',
          );
        }
        await tester.drag(list, const Offset(0, 600));
        await settle(tester);
      }
      expect(row(0), findsOneWidget);
      expect(find.text('Try Again'), findsNothing);
    });

    testWidgets('a failed page offers Try Again, and the retry loads it', (
      tester,
    ) async {
      final source = newSource()..failNextPage = true;
      await open(tester, source);

      await scrollUntil(tester, find.text('Try Again'), list: scrollable);
      expect(find.text('Try Again'), findsOneWidget);
      expect(source.asked, <String?>[null, '20']);

      await tester.ensureVisible(find.text('Try Again'));
      // A list that estimates its length can still grow once the button is
      // built: pull it up until the button is on the screen.
      final height =
          tester.view.physicalSize.height / tester.view.devicePixelRatio;
      for (var i = 0; i < 10; i++) {
        if (tester.getCenter(find.text('Try Again')).dy < height - 24) break;
        await tester.drag(
          scrollable ?? find.byType(Scrollable).first,
          const Offset(0, -120),
        );
        await settle(tester);
      }
      await tester.tap(find.text('Try Again'));
      await settle(tester);
      expect(find.text('Try Again'), findsNothing);
      expect(source.asked, <String?>[null, '20', '20']);
      await scrollUntil(tester, row(25), list: scrollable);
      expect(row(25), findsOneWidget);
    });

    testWidgets('a pull re-reads the first page', skip: !pulls, (tester) async {
      final source = newSource();
      await open(tester, source);
      expect(source.firstPageReads, 1);

      await pullToRefresh(tester, list: scrollable);

      expect(source.firstPageReads, 2);
      expect(row(0), findsOneWidget);
    });
  });
}
