import 'package:apparule/src/core/ui/code_input.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../helpers/pump_component.dart';

Widget _input({
  String? helper,
  String? error,
  bool enabled = true,
  ValueChanged<String>? onCompleted,
}) => SizedBox(
  width: 353,
  child: AppCodeInput(
    label: 'Verification Code',
    helperText: helper,
    errorText: error,
    enabled: enabled,
    onCompleted: onCompleted,
  ),
);

Iterable<AppCodeBoxState> _states(WidgetTester tester) =>
    tester.widgetList<AppCodeBox>(find.byType(AppCodeBox)).map((b) => b.state);

void main() {
  group('AppCodeBox', () {
    for (final brightness in Brightness.values) {
      for (final state in AppCodeBoxState.values) {
      }
    }
  });

  group('AppCodeInput', () {

    testWidgets('typing fills the cells and completes once', (tester) async {
      final completed = <String>[];
      await pumpComponent(tester, _input(onCompleted: completed.add));
      await tester.enterText(find.byType(TextField), '123');
      await tester.pump();
      expect(find.text('1'), findsOneWidget);
      expect(find.text('3'), findsOneWidget);
      expect(
        _states(tester).where((s) => s == AppCodeBoxState.filled),
        hasLength(3),
      );
      expect(completed, isEmpty);
      await tester.enterText(find.byType(TextField), '123456');
      await tester.pump();
      expect(completed, <String>['123456']);
    });

    testWidgets('only digits are accepted', (tester) async {
      await pumpComponent(tester, _input());
      await tester.enterText(find.byType(TextField), '1a2b');
      await tester.pump();
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        '12',
      );
    });

  });
}
