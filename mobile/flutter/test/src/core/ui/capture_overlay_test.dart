import 'package:apparule/src/core/ui/capture_overlay.dart';
import 'package:apparule/src/core/ui/countdown_ring.dart';
import 'package:apparule/src/core/ui/qc_hint_chip.dart';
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
      expect(find.text('Fit your whole body in the outline'), findsOneWidget);
      expect(find.text('Ready to Capture'), findsNothing);
    });

    testWidgets('aligned swaps the pill for the Ready Chip', (tester) async {
      await pumpGuide(
        tester,
        const CaptureOverlay(guide: CaptureGuide.aligned),
      );
      expect(find.text('Ready to Capture'), findsOneWidget);
      expect(find.text('Fit your whole body in the outline'), findsNothing);
    });

    testWidgets('too dark asks for better light in place of Ready', (
      tester,
    ) async {
      await pumpGuide(
        tester,
        const CaptureOverlay(guide: CaptureGuide.ready, tooDark: true),
      );
      expect(find.text('Too dark — move to brighter light'), findsOneWidget);
      expect(find.text('Ready to Capture'), findsNothing);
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

  group('outline placement', () {});
}
