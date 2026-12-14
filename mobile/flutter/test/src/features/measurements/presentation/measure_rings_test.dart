import 'package:apparule/src/core/ui/value_pill.dart';
import 'package:apparule/src/features/measurements/presentation/measure_rings.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../helpers/load_fonts.dart';
import '../../../../helpers/pump_app.dart';

void main() {
  setUpAll(loadAppFonts);

  const entries = <RingEntry>[
    (name: 'bust', label: 'Bust', value: '36.2 in'),
    (name: 'waist', label: 'Waist', value: '29.1 in'),
    (name: 'hip', label: 'Hip', value: '39.4 in'),
  ];

  // The iPad body's pills crossed the panel edge: a pill stays inside the
  // view its rings ride on, off its ring and off the other pills.
  for (final view in <Size>[
    const Size(373, 560), // the phone portrait's card
    const Size(393, 560), // the phone 3D stage
    const Size(427, 1150), // the iPad's tall panel (the overflow)
    const Size(600, 900),
  ]) {
    testWidgets('every pill stays inside a ${view.width}x${view.height} '
        'view, clear of the rings and each other', (tester) async {
      tester.view
        ..physicalSize = const Size(1024, 1366)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpApp(
        Center(
          child: SizedBox(
            key: const Key('view'),
            width: view.width,
            height: view.height,
            child: MeasureRings(
              entries: entries,
              selected: 'hip',
              onSelect: (_) {},
              allPills: true,
            ),
          ),
        ),
      );
      final box = tester.getRect(find.byKey(const Key('view')));
      final pills = <Rect>[
        for (final pill in find.byType(AppValuePill).evaluate())
          tester.getRect(find.byWidget(pill.widget)),
      ];
      // A ring is its 2 or 3 pixel line.
      final rings = <Rect>[
        for (final line
            in find
                .byWidgetPredicate(
                  (w) => w is SizedBox && (w.height == 2 || w.height == 3),
                )
                .evaluate())
          tester.getRect(find.byWidget(line.widget)),
      ];
      expect(rings, hasLength(3));
      expect(pills, hasLength(3));
      for (final pill in pills) {
        expect(pill.left, greaterThanOrEqualTo(box.left - 0.01));
        expect(pill.right, lessThanOrEqualTo(box.right + 0.01));
        for (final ring in rings) {
          final beside = pill.left >= ring.right || pill.right <= ring.left;
          final apart = pill.top >= ring.bottom || pill.bottom <= ring.top;
          expect(beside || apart, isTrue, reason: '$pill on ring $ring');
        }
        for (final other in pills) {
          if (identical(other, pill)) continue;
          expect(pill.overlaps(other), isFalse, reason: '$pill on $other');
        }
      }
    });
  }
}
