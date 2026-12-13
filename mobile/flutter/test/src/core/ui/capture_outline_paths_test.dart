import 'dart:ui';

import 'package:apparule/src/core/ui/capture_outline_paths.dart';
import 'package:apparule/src/core/utils/capture_pose.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('every traced outline fills its box and sits inside the viewfinder', () {
    for (final body in CaptureBody.values) {
      for (final pose in CapturePose.values) {
        final outline = captureOutlineOf(body, pose);
        final bounds = captureOutlinePath(outline.data).getBounds();
        expect(bounds.width, closeTo(outline.box.width, 6), reason: '$body');
        expect(bounds.height, closeTo(outline.box.height, 6), reason: '$body');
        for (final viewport in const <Size>[Size(353, 458), Size(372, 538)]) {
          final rect = captureOutlineRect(viewport, outline);
          expect(rect.left, greaterThanOrEqualTo(0));
          expect(rect.right, lessThanOrEqualTo(viewport.width));
          expect(rect.top, greaterThanOrEqualTo(0));
          expect(rect.bottom, lessThanOrEqualTo(viewport.height));
        }
      }
    }
  });
}
