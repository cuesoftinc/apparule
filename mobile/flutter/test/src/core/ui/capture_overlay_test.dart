import 'package:apparule/src/core/ui/capture_outline_paths.dart';
import 'package:apparule/src/core/ui/capture_overlay.dart';
import 'package:apparule/src/core/ui/countdown_ring.dart';
import 'package:apparule/src/core/ui/qc_hint_chip.dart';
import 'package:apparule/src/core/utils/capture_pose.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../helpers/pump_app.dart';

void main() {
  group('CaptureOverlay', () {
    Future<void> pumpGuide(WidgetTester tester, CaptureOverlay overlay) async {
      await tester.pumpApp(
        SingleChildScrollView(
          child: Center(child: SizedBox(width: 270, child: overlay)),
        ),
      );
      // The searching silhouette pulses — fixed frame, never settle.
      await tester.pump(const Duration(milliseconds: 50));
    }

    testWidgets('searching shows the outline instruction', (tester) async {
      await pumpGuide(
        tester,
        const CaptureOverlay(guide: CaptureGuide.searching),
      );
      expect(find.text('Fit Your Whole Body in the Outline'), findsOneWidget);
      expect(find.text('Ready to Capture'), findsNothing);
    });

    testWidgets('aligned swaps the pill for the Ready Chip', (tester) async {
      await pumpGuide(
        tester,
        const CaptureOverlay(guide: CaptureGuide.aligned),
      );
      expect(find.text('Ready to Capture'), findsOneWidget);
      expect(find.text('Fit Your Whole Body in the Outline'), findsNothing);
    });

    testWidgets('countdown guide hosts the CountdownRing', (tester) async {
      await pumpGuide(
        tester,
        const CaptureOverlay(
          guide: CaptureGuide.countdown,
          countdown: CountdownCount.two,
        ),
      );
      expect(find.byType(CountdownRing), findsOneWidget);
      expect(find.text('2'), findsOneWidget);
    });

    testWidgets('qc-hint guide surfaces exactly one chip', (tester) async {
      await pumpGuide(
        tester,
        const CaptureOverlay(
          guide: CaptureGuide.qcHint,
          qcCode: QcFailCode.tooFar,
        ),
      );
      expect(find.byType(QCHintChip), findsOneWidget);
      expect(find.text('Move closer — fill more of the frame'), findsOneWidget);
    });
  });

  group('outline placement', () {
    void expectRect(Rect got, List<double> want) {
      expect(got.left, closeTo(want[0], 1));
      expect(got.top, closeTo(want[1], 1));
      expect(got.width, closeTo(want[2], 1));
      expect(got.height, closeTo(want[3], 1));
    }

    test('matches the Figma placement on iOS and Android', () {
      expectRect(
        captureOutlineRect(const Size(353, 458), CapturePose.front),
        <double>[58.66, 36.5, 234.69, 377.13],
      );
      expectRect(
        captureOutlineRect(const Size(372, 538), CapturePose.front),
        <double>[47.57, 42.88, 275.69, 443.01],
      );
      expectRect(
        captureOutlineRect(const Size(353, 458), CapturePose.side),
        <double>[123.81, 36.47, 106.07, 377.62],
      );
      expectRect(
        captureOutlineRect(const Size(372, 538), CapturePose.side),
        <double>[124.11, 42.84, 124.6, 443.58],
      );
    });

    test('stays inside the viewport at every phone width and height', () {
      var checked = 0;
      for (final pose in CapturePose.values) {
        for (var width = 280.0; width <= 390; width += 10) {
          for (var height = 260.0; height <= 540; height += 20) {
            final rect = captureOutlineRect(Size(width, height), pose);
            expect(rect.left, greaterThanOrEqualTo(width * 0.05));
            expect(rect.right, lessThanOrEqualTo(width * 0.95));
            expect(rect.top, greaterThan(0));
            expect(rect.bottom, lessThan(height));
            checked++;
          }
        }
      }
      expect(checked, greaterThan(0));
    });

    test('the outline path spans its own box head to feet', () {
      final front = captureOutlinePath(captureOutlineFront).getBounds();
      expect(front.width, closeTo(captureOutlineFrontBox.width, 0.5));
      expect(front.height, closeTo(captureOutlineFrontBox.height, 0.5));
      final side = captureOutlinePath(captureOutlineSide).getBounds();
      expect(side.width, closeTo(captureOutlineSideBox.width, 0.5));
      expect(side.height, closeTo(captureOutlineSideBox.height, 0.5));
    });
  });
}
