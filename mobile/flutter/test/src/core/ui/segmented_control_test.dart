import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/app_platform.dart';
import 'package:apparule/src/core/ui/segmented_control.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../helpers/pump_component.dart';
import '../../../helpers/state_suite.dart';

const _angles = <(String, String)>[
  ('front', 'Front'),
  ('side', 'Side'),
  ('back', 'Back'),
];

Widget _control(
  String selected,
  ValueChanged<String>? onChanged, {
  AppPlatform? platform,
}) => AppSegmentedControl<String>(
  segments: _angles,
  selected: selected,
  onChanged: onChanged,
  platform: platform,
);

void main() {
  for (final platform in AppPlatform.values) {
    stateSuite(
      'AppSegmentedControl ${platform.name}',
      (onPressed) => _control(
        'front',
        onPressed == null ? null : (_) => onPressed(),
        platform: platform,
      ),
      () => find.text('Side'),
    );
  }

  group('AppSegmentedControl', () {
    for (final brightness in Brightness.values) {

    }

    testWidgets('tapping a segment reports its value', (tester) async {
      final picked = <String>[];
      await pumpComponent(
        tester,
        _control('front', picked.add, platform: AppPlatform.ios),
      );
      await tester.tap(find.text('Back'));
      await tester.tap(find.text('Side'));
      expect(picked, <String>['back', 'side']);
    });

    testWidgets('a null onChanged disables every segment', (tester) async {
      await pumpComponent(
        tester,
        _control('front', null, platform: AppPlatform.android),
      );
      expect(dimmedTo(tester, find.text('Side'), 0.4), isTrue);
    });

    testWidgets('exposes selected semantics', (tester) async {
      final handle = tester.ensureSemantics();
      await pumpComponent(
        tester,
        _control('side', (_) {}, platform: AppPlatform.ios),
      );
      expect(
        tester.getSemantics(find.bySemanticsLabel('Side')),
        matchesSemantics(
          label: 'Side',
          isButton: true,
          isSelected: true,
          isEnabled: true,
          hasEnabledState: true,
          hasSelectedState: true,
          isFocusable: true,
          hasTapAction: true,
        ),
      );
      handle.dispose();
    });

    testWidgets('a selection outside the segments is refused', (tester) async {
      await pumpComponent(tester, _control('nowhere', (_) {}));
      expect(tester.takeException(), isA<AssertionError>());
    });
  });
}
