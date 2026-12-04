import 'package:apparule/src/core/ui/app_select.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../helpers/pump_component.dart';
import '../../../helpers/state_suite.dart';

void main() {
  stateSuite(
    'AppSelectField',
    (onPressed) => SizedBox(
      width: 353,
      child: AppSelectField(
        label: 'Bank',
        hintText: 'Choose a bank',
        onPressed: onPressed,
      ),
    ),
    () => find.text('Choose a bank'),
  );

  testWidgets('AppSelectField shows the hint, then the chosen value', (
    tester,
  ) async {
    await pumpComponent(
      tester,
      const SizedBox(
        width: 353,
        child: AppSelectField(
          label: 'Bank',
          hintText: 'Choose a bank',
          onPressed: null,
        ),
      ),
    );
    expect(find.text('Bank'), findsOneWidget);
    expect(find.text('Choose a bank'), findsOneWidget);

    await pumpComponent(
      tester,
      const SizedBox(
        width: 353,
        child: AppSelectField(
          label: 'Bank',
          value: 'GTBank',
          hintText: 'Choose a bank',
          errorText: 'Pick a bank',
          onPressed: null,
        ),
      ),
    );
    expect(find.text('GTBank'), findsOneWidget);
    expect(find.text('Choose a bank'), findsNothing);
    expect(find.text('Pick a bank'), findsOneWidget);
  });

  testWidgets('showAppSelectSheet returns the tapped value and null on '
      'dismiss', (tester) async {
    String? picked;
    var done = false;
    await pumpComponent(
      tester,
      Builder(
        builder: (context) => AppSelectField(
          label: 'Bank',
          hintText: 'Choose a bank',
          onPressed: () async {
            picked = await showAppSelectSheet<String>(
              context,
              title: 'Bank',
              selected: 'access',
              options: const <AppSelectOption<String>>[
                AppSelectOption<String>(value: 'gtb', label: 'GTBank'),
                AppSelectOption<String>(
                  value: 'access',
                  label: 'Access Bank',
                  detail: 'Selected',
                ),
              ],
            );
            done = true;
          },
        ),
      ),
    );

    await tester.tap(find.text('Choose a bank'));
    await tester.pumpAndSettle();
    expect(find.text('GTBank'), findsOneWidget);
    expect(find.text('Selected'), findsOneWidget);

    await tester.tap(find.text('GTBank'));
    await tester.pumpAndSettle();
    expect(done, isTrue);
    expect(picked, 'gtb');
    expect(find.text('GTBank'), findsNothing);

    // A dismissed sheet resolves null.
    done = false;
    await tester.tap(find.text('Choose a bank'));
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('Close'));
    await tester.pumpAndSettle();
    expect(done, isTrue);
    expect(picked, isNull);
  });
}
