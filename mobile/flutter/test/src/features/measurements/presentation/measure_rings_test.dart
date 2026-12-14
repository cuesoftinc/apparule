import 'package:apparule/src/core/ui/value_pill.dart';
import 'package:apparule/src/features/measurements/presentation/measure_rings.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../helpers/pump_app.dart';

void main() {
  const entries = <RingEntry>[
    (name: 'bust', label: 'Bust', value: '36.2 in'),
    (name: 'waist', label: 'Waist', value: '29.1 in'),
    (name: 'hip', label: 'Hip', value: '39.4 in'),
  ];

  // The iPad body's pills crossed the panel edge: a pill stays inside the
  // view its rings ride on, however narrow.
  for (final width in <double>[240, 340, 600]) {
    testWidgets('every pill stays inside a $width-wide view', (tester) async {
      await tester.pumpApp(
        Center(
          child: SizedBox(
            key: const Key('view'),
            width: width,
            height: 560,
            child: MeasureRings(
              entries: entries,
              selected: 'hip',
              onSelect: (_) {},
              allPills: true,
            ),
          ),
        ),
      );
      final view = tester.getRect(find.byKey(const Key('view')));
      final pills = find.byType(AppValuePill);
      expect(pills, findsNWidgets(3));
      for (final pill in pills.evaluate()) {
        final rect = tester.getRect(find.byWidget(pill.widget));
        expect(rect.left, greaterThanOrEqualTo(view.left - 0.01));
        expect(rect.right, lessThanOrEqualTo(view.right + 0.01));
      }
    });
  }
}
