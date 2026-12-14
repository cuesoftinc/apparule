import 'package:apparule/src/core/ui/adaptive/adaptive_spec.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // Pages drawn on the Ground need the strip under the rail on it too, or a
  // white gutter shows beside the rail.
  test('LivePage routes sit on the Ground on an iPad', () {
    for (final path in <String>[
      '/orders',
      '/events',
      '/tickets',
      '/event-invites',
      '/models',
      '/models/edit',
      '/bookings',
      '/press',
      '/wholesale/orders',
    ]) {
      expect(
        adaptiveSpecFor(path, WindowClass.expanded).grey,
        isTrue,
        reason: path,
      );
    }
    expect(adaptiveSpecFor('/profile', WindowClass.expanded).grey, isFalse);
  });
}
