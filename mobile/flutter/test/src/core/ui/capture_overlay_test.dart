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
      expect(got.left, closeTo(want[0], 2));
      expect(got.top, closeTo(want[1], 1));
      expect(got.width, closeTo(want[2], 1));
      expect(got.height, closeTo(want[3], 1));
    }

    test('matches the Figma placement on iOS and Android', () {
      expectRect(
        captureOutlineRect(const Size(353, 458), CapturePose.front),
        <double>[50.76, 36.5, 249.49, 376.67],
      );
      expectRect(
        captureOutlineRect(const Size(372, 538), CapturePose.front),
        <double>[38.88, 42.88, 293.07, 442.46],
      );
      expectRect(
        captureOutlineRect(const Size(353, 458), CapturePose.side),
        <double>[123.4, 36.32, 108.49, 376.67],
      );
      expectRect(
        captureOutlineRect(const Size(372, 538), CapturePose.side),
        <double>[124.21, 42.66, 127.43, 442.46],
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
      // Control points of the smooth curves lie outside the drawn line, so
      // the extent is read from points along the path.
      Rect tight(Path path) {
        var rect = Rect.zero;
        var first = true;
        for (final metric in path.computeMetrics()) {
          for (var d = 0.0; d <= metric.length; d += 0.25) {
            final p = metric.getTangentForOffset(d)!.position;
            rect = first
                ? Rect.fromLTWH(p.dx, p.dy, 0, 0)
                : rect.expandToInclude(Rect.fromLTWH(p.dx, p.dy, 0, 0));
            first = false;
          }
        }
        return rect;
      }

      final front = tight(captureOutlinePath(captureOutlineFront));
      expect(front.left, closeTo(0, 0.5));
      expect(front.top, closeTo(0, 0.5));
      expect(front.width, closeTo(captureOutlineFrontBox.width, 0.5));
      expect(front.height, closeTo(captureOutlineFrontBox.height, 0.5));
      final side = tight(captureOutlinePath(captureOutlineSide));
      expect(side.left, closeTo(0, 0.5));
      expect(side.top, closeTo(0, 0.5));
      expect(side.width, closeTo(captureOutlineSideBox.width, 0.5));
      expect(side.height, closeTo(captureOutlineSideBox.height, 0.5));
    });
  });
}
