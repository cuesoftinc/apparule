import 'package:apparule/src/core/ui/feed_tabs.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../helpers/pump_component.dart';

const _tabs = <(String, String)>[
  ('following', 'Following'),
  ('forYou', 'For You'),
  ('runways', 'Runways'),
];

Widget _feedTabs(String selected, ValueChanged<String> onChanged) =>
    AppFeedTabs<String>(tabs: _tabs, selected: selected, onChanged: onChanged);

void main() {
  for (final brightness in Brightness.values) {
    final colors = colorsOf(brightness);
  }

  group('AppFeedTabs', () {

    testWidgets('tapping a tab reports its value', (tester) async {
      final picked = <String>[];
      await pumpComponent(tester, _feedTabs('following', picked.add));
      await tester.tap(find.text('Runways'));
      expect(picked, <String>['runways']);
    });

    testWidgets('exposes selected semantics', (tester) async {
      final handle = tester.ensureSemantics();
      await pumpComponent(tester, _feedTabs('forYou', (_) {}));
      expect(
        tester.getSemantics(find.bySemanticsLabel('For You')),
        matchesSemantics(
          label: 'For You',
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
  });
}
