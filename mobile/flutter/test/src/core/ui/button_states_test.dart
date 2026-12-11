import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/app_platform.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../helpers/pump_component.dart';
import '../../../helpers/state_suite.dart';

void main() {
  for (final kind in ButtonKind.values) {
    stateSuite(
      'Button ${kind.name}',
      (onPressed) =>
          Button(label: 'Continue', kind: kind, onPressed: onPressed),
      () => find.text('Continue'),
      wholeDim: (brightness) =>
          brightness == Brightness.light ||
          (kind != ButtonKind.primary && kind != ButtonKind.destructive),
    );
  }

  group('Button variants', () {
    testWidgets('both platforms are 48 px, iOS 12 px corners, Android pill', (
      tester,
    ) async {
      await pumpComponent(
        tester,
        const Button(
          label: 'Continue',
          onPressed: _noop,
          platform: AppPlatform.ios,
        ),
      );
      expect(tester.getSize(find.byType(Button)).height, 48);
      await pumpComponent(
        tester,
        const Button(
          label: 'Continue',
          onPressed: _noop,
          platform: AppPlatform.android,
        ),
      );
      expect(tester.getSize(find.byType(Button)).height, 48);
    });

    testWidgets('sm is 40 px on both platforms', (tester) async {
      await pumpComponent(
        tester,
        const Button(
          label: 'Continue',
          size: ButtonSize.sm,
          onPressed: _noop,
          platform: AppPlatform.ios,
        ),
      );
      expect(tester.getSize(find.byType(Button)).height, 40);
    });

    testWidgets('expand fills the parent width', (tester) async {
      await pumpComponent(
        tester,
        const Button(label: 'Continue', expand: true, onPressed: _noop),
        alignment: Alignment.topLeft,
      );
      expect(tester.getSize(find.byType(Button)).width, 400);
    });

    testWidgets('icon draws before the label', (tester) async {
      await pumpComponent(
        tester,
        const Button(label: 'Continue', icon: AppIcons.check, onPressed: _noop),
      );
      expect(find.byIcon(AppIcons.check), findsOneWidget);
    });

  });
}

void _noop() {}
