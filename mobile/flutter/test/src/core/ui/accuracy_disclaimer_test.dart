import 'package:apparule/src/core/ui/accuracy_disclaimer.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../helpers/pump_app.dart';

void main() {
  testWidgets('says measurements are estimates and the decision is yours', (
    tester,
  ) async {
    await tester.pumpApp(const AccuracyDisclaimer());

    expect(
      find.text(
        'Measurements are estimates, and decisions about making a garment '
        'are yours.',
      ),
      findsOneWidget,
    );
  });
}
