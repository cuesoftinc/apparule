import 'package:apparule/src/core/theme/app_theme.dart';
import 'package:apparule/src/core/theme/tablet_type_step.dart';
import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/ui/adaptive/fit_ratio.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:flutter/widgets.dart';
import 'package:material_ui/material_ui.dart' show Theme;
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
  _typeStepTests();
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

void _typeStepTests() {
  group('the tablet type step', () {
    test('body is 17 pt, the phone keeps 14', () {
      expect(AppTypography.tablet.body.fontSize, 17);
      expect(AppTypography.standard.body.fontSize, 14);
      expect(AppTypography.tablet.button.fontSize, 17);
    });

    testWidgets('a 744 window reads the tablet step, a 390 window the phone', (
      tester,
    ) async {
      Future<double?> bodyAt(Size size) async {
        tester.view
          ..devicePixelRatio = 1
          ..physicalSize = size;
        addTearDown(tester.view.reset);
        double? seen;
        await tester.pumpWidget(
          MediaQuery(
            data: MediaQueryData(size: size),
            child: Theme(
              data: AppTheme.light(),
              child: TabletTypeStep(
                child: Builder(
                  builder: (context) {
                    seen = context.appType.body.fontSize;
                    return const SizedBox();
                  },
                ),
              ),
            ),
          ),
        );
        return seen;
      }

      expect(await bodyAt(const Size(744, 1133)), 17);
      expect(await bodyAt(const Size(390, 844)), 14);
    });
  });
}
