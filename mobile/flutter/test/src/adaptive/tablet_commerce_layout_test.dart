import 'package:apparule/src/core/ui/adaptive/fit_ratio.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

const List<Size> _portrait = <Size>[
  Size(744, 1133),
  Size(834, 1194),
  Size(800, 1280),
];
const List<Size> _landscape = <Size>[
  Size(1133, 744),
  Size(1194, 834),
  Size(1280, 800),
];

void main() {
  group(
    'capture and media pages sit side by side only in expanded landscape',
    () {
      test('portrait iPad and Android windows stack', () {
        for (final size in _portrait) {
          expect(AdaptiveMetrics.sideBySide(size), isFalse, reason: '$size');
        }
      });

      test('landscape windows from 840 wide go side by side', () {
        for (final size in _landscape) {
          expect(AdaptiveMetrics.sideBySide(size), isTrue, reason: '$size');
        }
      });

      test('a medium landscape window stacks', () {
        expect(AdaptiveMetrics.sideBySide(const Size(800, 600)), isFalse);
      });

      test('the capture pane stays between 340 and 420', () {
        for (final size in _landscape) {
          final width = AdaptiveMetrics.capturePaneWidth(size.width);
          expect(width, inInclusiveRange(340, 420), reason: '$size');
        }
      });
    },
  );

  group('FitRatio keeps a shape', () {
    test('3:4 in a tall room is as wide as the room', () {
      final size = FitRatio.sizeIn(const Size(600, 900), 3 / 4);
      expect(size.width, closeTo(600, 0.01));
      expect(size.height, closeTo(800, 0.01));
    });

    test('9:16 in a wide room is as tall as the room', () {
      final size = FitRatio.sizeIn(const Size(900, 500), 9 / 16);
      expect(size.height, closeTo(500, 0.01));
      expect(size.width, closeTo(281.25, 0.01));
    });

    testWidgets('the child is centred at its own ratio', (tester) async {
      await tester.pumpWidget(
        const Directionality(
          textDirection: TextDirection.ltr,
          child: SizedBox(
            width: 700,
            height: 500,
            child: FitRatio(ratio: 9 / 16, child: SizedBox.expand()),
          ),
        ),
      );
      final rect = tester.getRect(find.byType(SizedBox).last);
      expect(rect.width / rect.height, closeTo(9 / 16, 0.01));
      expect(rect.center.dx, closeTo(350, 0.5));
    });
  });
}
