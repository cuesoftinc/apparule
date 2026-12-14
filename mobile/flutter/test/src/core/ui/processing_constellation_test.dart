import 'dart:typed_data';

import 'package:apparule/src/core/ui/processing_constellation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../helpers/pump_app.dart';

/// One transparent pixel: a real photo stand-in.
final Uint8List _png = Uint8List.fromList(<int>[
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D, //
  0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01, //
  0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4, 0x89, 0x00, 0x00, 0x00, //
  0x0A, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00, //
  0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00, 0x00, 0x00, 0x00, 0x49, //
  0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82, //
]);

Finder _pose() => find.descendant(
  of: find.byType(ProcessingConstellation),
  matching: find.byWidgetPredicate(
    (w) => w is CustomPaint && w.painter != null,
  ),
);

void main() {
  // The owner's "Measuring…" screen drew the card's fixed pose (arms down)
  // over their own photo (arms out): it read as landmarks found in the wrong
  // places. No landmarks reach the app, so no pose stands over a person.
  testWidgets('over a captured photo, no drawn pose stands on the body', (
    tester,
  ) async {
    await tester.pumpApp(
      Center(
        child: SizedBox(
          width: 300,
          child: ProcessingConstellation(
            state: ProcessingState.processing,
            image: MemoryImage(_png),
            showStatus: false,
          ),
        ),
      ),
    );
    await tester.pump();
    expect(_pose(), findsNothing);
  });

  testWidgets('on the bare card, the constellation draws', (tester) async {
    await tester.pumpApp(
      const Center(
        child: SizedBox(
          width: 300,
          child: ProcessingConstellation(
            state: ProcessingState.success,
            showStatus: false,
          ),
        ),
      ),
    );
    await tester.pump();
    expect(_pose(), findsOneWidget);
  });
}
