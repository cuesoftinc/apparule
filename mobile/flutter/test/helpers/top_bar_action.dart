import 'package:apparule/src/core/ui/header.dart';
import 'package:flutter_test/flutter_test.dart';

/// The check in the top bar that an `AppScreen` makes of its first Button,
/// found by the label it carries as its accessibility label.
Finder topBarAction(String label) => find.byWidgetPredicate(
  (widget) => widget is AppTopBarAction && widget.label == label,
  description: 'top bar action "$label"',
);

/// True when the labelled top bar check is tappable.
bool topBarActionEnabled(WidgetTester tester, String label) {
  final action = tester.widget<AppTopBarAction>(topBarAction(label));
  return action.onPressed != null && !action.loading;
}
