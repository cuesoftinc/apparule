import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// The text box a Height Field labels `Height, feet`, `Height, inches` or
/// `Height, centimetres`.
Finder heightBox(String label) => find.descendant(
  of: find.byWidgetPredicate(
    (widget) => widget is Semantics && widget.properties.label == label,
  ),
  matching: find.byType(TextField),
);

/// What a height box holds.
String heightBoxText(WidgetTester tester, String label) =>
    tester.widget<TextField>(heightBox(label)).controller!.text;

/// Types into the feet and inches boxes.
Future<void> enterHeight(
  WidgetTester tester, {
  required String feet,
  required String inches,
}) async {
  await tester.enterText(heightBox('Height, feet'), feet);
  await tester.enterText(heightBox('Height, inches'), inches);
  await tester.pump();
}
