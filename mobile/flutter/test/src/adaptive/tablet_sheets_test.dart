import 'package:apparule/src/core/ui/sheet.dart';
import 'package:apparule/src/core/ui/side_rail.dart';
import 'package:apparule/src/features/ads/presentation/ad_sheets.dart';
import 'package:apparule/src/features/auth/data/auth_repository_fake.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/boot_app.dart';
import 'adaptive_helpers.dart';

/// Sheets and menus at the six tablet sizes: iPad mini and 11 inch in both
/// orientations, and the Android tablet at 800 and 1280.
const List<Size> _sizes = <Size>[
  Size(744, 1133),
  Size(834, 1194),
  Size(1133, 744),
  Size(1194, 834),
  Size(800, 1280),
  Size(1280, 800),
];

Future<BuildContext> _open(WidgetTester tester, Size size) async {
  useWindow(tester, size);
  await pumpBootedApp(
    tester,
    reducedMotion: true,
    authRepository: AuthRepositoryFake(
      initialSession: AuthRepositoryFake.seedSession,
    ),
  );
  routerOf(tester).go('/');
  await tester.pumpAndSettle();
  return routerOf(tester).routerDelegate.navigatorKey.currentContext!;
}

final Finder _railCreate = find.descendant(
  of: find.byType(AppSideRail),
  matching: find.bySemanticsLabel('Create'),
);

void main() {
  for (final size in _sizes) {
    final name = '${size.width.toInt()}x${size.height.toInt()}';
    group('Sheets at $name', () {
      testWidgets('Report Ad: a row files the report, closes only the sheet', (
        tester,
      ) async {
        final context = await _open(tester, size);
        final before = routerOf(tester).routerDelegate.currentConfiguration.uri;
        final done = showAdReport(context, serveId: 'serve-1');
        await tester.pumpAndSettle();
        expect(find.byType(Sheet), findsOneWidget);
        final card = tester.getRect(find.byType(Sheet));
        expect(card.center.dx, closeTo(size.width / 2, 2));
        expect(card.width, closeTo(sheetCardWidth(size), 1));
        await tester.tap(find.text('It is spam'));
        await tester.pumpAndSettle();
        await done;
        expect(find.byType(Sheet), findsNothing);
        expect(
          routerOf(tester).routerDelegate.currentConfiguration.uri,
          before,
        );
        expect(tester.takeException(), isNull);
      });

      testWidgets('Ad Why: Close dismisses the card and keeps the page', (
        tester,
      ) async {
        final context = await _open(tester, size);
        final before = routerOf(tester).routerDelegate.currentConfiguration.uri;
        final done = showAdWhy(context, serveId: 'serve-1');
        await tester.pumpAndSettle();
        expect(find.byType(Sheet), findsOneWidget);
        await tester.tapAt(const Offset(4, 4));
        await tester.pumpAndSettle();
        await done;
        expect(find.byType(Sheet), findsNothing);
        expect(
          routerOf(tester).routerDelegate.currentConfiguration.uri,
          before,
        );
      });

      testWidgets('Create menu stands beside the rail plus, page undimmed', (
        tester,
      ) async {
        await _open(tester, size);
        await tester.tap(_railCreate);
        await tester.pumpAndSettle();
        final plus = tester.getRect(_railCreate);
        final story = tester.getRect(find.text('Story'));
        expect(story.left, greaterThan(plus.right));
        expect(find.byType(AppSideRail), findsOneWidget);
        await tester.tapAt(Offset(size.width - 4, 4));
        await tester.pumpAndSettle();
        expect(find.text('Story'), findsNothing);
      });
    });
  }
}
