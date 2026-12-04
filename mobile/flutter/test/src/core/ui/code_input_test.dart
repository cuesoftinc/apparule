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
        testWidgets('${state.name} (${brightness.name})', (tester) async {
          final colors = colorsOf(brightness);
          await pumpComponent(
            tester,
            SizedBox(
              width: 48,
              child: AppCodeBox(
                value: state == AppCodeBoxState.filled ? '7' : '',
                state: state,
              ),
            ),
            brightness: brightness,
          );
          final box = tester
              .widgetList<Container>(find.byType(Container))
              .map((c) => c.decoration)
              .whereType<BoxDecoration>()
              .first;
          final border = (box.border! as Border).top;
          switch (state) {
            case AppCodeBoxState.error:
              expect(border.color, colors.stateDanger);
              expect(border.width, 1.5);
            case AppCodeBoxState.focus:
              expect(border.color, colors.focusRing);
              expect(border.width, 2);
            case AppCodeBoxState.disabled:
              expect(box.color, colors.bgRaised);
            case AppCodeBoxState.hover:
              expect(border.color, colors.textSecondary);
            case AppCodeBoxState.empty:
            case AppCodeBoxState.filled:
              expect(border.color, colors.lineStrong);
          }
          expect(
            find.text('7'),
            state == AppCodeBoxState.filled ? findsOneWidget : findsNothing,
          );
        });
      }
    }
  });

  group('AppCodeInput', () {
    testWidgets('starts empty with a helper line', (tester) async {
      await pumpComponent(tester, _input(helper: 'We sent a 6 digit code.'));
      expect(find.byType(AppCodeBox), findsNWidgets(6));
      expect(_states(tester).every((s) => s == AppCodeBoxState.empty), isTrue);
      expect(find.text('We sent a 6 digit code.'), findsOneWidget);
    });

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

    testWidgets('focus puts the caret box in the Focus state', (tester) async {
      await pumpComponent(tester, _input());
      await tester.tap(find.byType(TextField));
      await tester.pump();
      expect(_states(tester).first, AppCodeBoxState.focus);
    });

    testWidgets('an error replaces the helper and marks every cell', (
      tester,
    ) async {
      await pumpComponent(
        tester,
        _input(helper: 'We sent a code.', error: 'That code is not right.'),
      );
      expect(find.text('We sent a code.'), findsNothing);
      expect(find.text('That code is not right.'), findsOneWidget);
      expect(_states(tester).every((s) => s == AppCodeBoxState.error), isTrue);
    });

    testWidgets('disabled marks every cell disabled', (tester) async {
      await pumpComponent(tester, _input(enabled: false));
      expect(
        _states(tester).every((s) => s == AppCodeBoxState.disabled),
        isTrue,
      );
    });
  });
}
