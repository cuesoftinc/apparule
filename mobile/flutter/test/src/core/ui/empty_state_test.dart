import 'package:apparule/src/core/ui/empty_state.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../helpers/pump_app.dart';

/// The Figma `Empty State` (284:2072) frame is 361 wide: 24 px side and 32 px
/// vertical padding, a 64 px disc with a 28 px glyph, a Heading title line, a
/// body up to 280 px, a 160 x 44 button, 12 px between the parts.
const double _figmaWidth = 361;

Future<void> _pumpState(WidgetTester tester, Widget state) => tester.pumpApp(
  Align(
    alignment: Alignment.topLeft,
    child: SizedBox(width: _figmaWidth, child: state),
  ),
);

Finder get _button => find.byWidgetPredicate(
  (widget) => widget is Container && widget.constraints?.minWidth == 160,
);

void main() {
  group('EmptyState copy (Figma Empty State instances)', () {
    testWidgets('a kind with a button draws none without a handler', (
      tester,
    ) async {
      await _pumpState(tester, const EmptyState(kind: EmptyStateKind.orders));
      expect(_button, findsNothing);
    });

    testWidgets('camera-permission carries the manual-entry escape hatch', (
      tester,
    ) async {
      var secondary = 0;
      await _pumpState(
        tester,
        EmptyState(
          kind: EmptyStateKind.cameraPermission,
          onCta: () {},
          onSecondaryCta: () => secondary++,
        ),
      );

      await tester.tap(find.text('Enter manually instead'));
      await tester.pump(const Duration(milliseconds: 200));

      expect(secondary, 1);
    });

    testWidgets('overrides replace the kind copy', (tester) async {
      await _pumpState(
        tester,
        const EmptyState(
          kind: EmptyStateKind.looks,
          title: 'No saved looks yet',
          body: 'Save outfits you love.',
        ),
      );
      expect(find.text('No saved looks yet'), findsOneWidget);
      expect(find.text('No looks yet'), findsNothing);
    });
  });
}
