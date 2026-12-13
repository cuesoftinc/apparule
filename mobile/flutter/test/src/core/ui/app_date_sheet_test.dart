import 'package:apparule/src/core/ui/app_date_sheet.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../helpers/pump_component.dart';

void main() {
  DateTime? picked;

  Future<void> open(
    WidgetTester tester, {
    required DateTime initial,
    required DateTime first,
    required DateTime last,
    Brightness brightness = Brightness.light,
  }) async {
    picked = null;
    await pumpComponent(
      tester,
      Builder(
        builder: (context) => TextButton(
          onPressed: () async {
            picked = await showAppDateSheet(
              context,
              title: 'Delivery Date',
              confirmLabel: 'Done',
              previousMonthLabel: 'Previous month',
              nextMonthLabel: 'Next month',
              initial: initial,
              first: first,
              last: last,
            );
          },
          child: const Text('Open'),
        ),
      ),
      brightness: brightness,
      size: const Size(400, 900),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
  }

  for (final brightness in Brightness.values) {
    testWidgets('picks a day and confirms (${brightness.name})', (
      tester,
    ) async {
      await open(
        tester,
        initial: DateTime(2026, 7, 10),
        first: DateTime(2026, 7),
        last: DateTime(2026, 9, 30),
        brightness: brightness,
      );

      expect(find.text('Delivery Date'), findsOneWidget);
      expect(find.text('July 2026'), findsOneWidget);

      await tester.tap(find.bySemanticsLabel('July 22, 2026'));
      await tester.pump();
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();
      expect(picked, DateTime(2026, 7, 22));
    });
  }

  testWidgets('confirming without a tap returns the initial day', (
    tester,
  ) async {
    await open(
      tester,
      initial: DateTime(2026, 7, 10),
      first: DateTime(2026, 7),
      last: DateTime(2026, 9, 30),
    );

    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(picked, DateTime(2026, 7, 10));
  });

  testWidgets('month arrows move within the bounds and disable at the '
      'edges', (tester) async {
    await open(
      tester,
      initial: DateTime(2026, 7, 10),
      first: DateTime(2026, 7),
      last: DateTime(2026, 8, 31),
    );

    // First month: no way back.
    await tester.tap(find.bySemanticsLabel('Previous month'));
    await tester.pump();
    expect(find.text('July 2026'), findsOneWidget);

    await tester.tap(find.bySemanticsLabel('Next month'));
    await tester.pump();
    expect(find.text('August 2026'), findsOneWidget);

    // Last month: no way forward.
    await tester.tap(find.bySemanticsLabel('Next month'));
    await tester.pump();
    expect(find.text('August 2026'), findsOneWidget);
  });

  testWidgets('days outside the bounds ignore taps', (tester) async {
    await open(
      tester,
      initial: DateTime(2026, 7, 10),
      first: DateTime(2026, 7, 5),
      last: DateTime(2026, 7, 20),
    );

    await tester.tap(
      find.bySemanticsLabel('July 2, 2026'),
      warnIfMissed: false,
    );
    await tester.tap(
      find.bySemanticsLabel('July 28, 2026'),
      warnIfMissed: false,
    );
    await tester.pump();
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(picked, DateTime(2026, 7, 10));
  });
}
