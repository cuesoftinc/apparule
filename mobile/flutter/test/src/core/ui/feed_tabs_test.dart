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
    group('AppFeedTabs states (${brightness.name})', () {
      testWidgets('Default draws no state layer and no ring', (tester) async {
        await pumpComponent(
          tester,
          _feedTabs('following', (_) {}),
          brightness: brightness,
        );
        expect(fillOf(colors.overlayHover), findsNothing);
        expect(fillOf(colors.overlayPressed), findsNothing);
        expect(focusRingOf(colors.focusRing), findsNothing);
      });

      testWidgets('Hover draws the hover layer', (tester) async {
        await pumpComponent(
          tester,
          _feedTabs('following', (_) {}),
          brightness: brightness,
        );
        await hoverOver(tester, find.text('Runways'));
        expect(fillOf(colors.overlayHover), findsOneWidget);
      });

      testWidgets('Pressed draws the pressed layer and releases', (
        tester,
      ) async {
        await pumpComponent(
          tester,
          _feedTabs('following', (_) {}),
          brightness: brightness,
        );
        final gesture = await pressDown(tester, find.text('Runways'));
        expect(fillOf(colors.overlayPressed), findsOneWidget);
        await gesture.up();
        await tester.pump(const Duration(milliseconds: 300));
        expect(fillOf(colors.overlayPressed), findsNothing);
      });

      testWidgets('Focus draws the 2 px focus ring', (tester) async {
        await pumpComponent(
          tester,
          _feedTabs('following', (_) {}),
          brightness: brightness,
        );
        await tabFocus(tester);
        expect(focusRingOf(colors.focusRing), findsOneWidget);
      });
    });
  }

  group('AppFeedTabs', () {
    for (final brightness in Brightness.values) {
      testWidgets('selected tab has the accent indicator and label '
          '(${brightness.name})', (tester) async {
        final colors = colorsOf(brightness);
        await pumpComponent(
          tester,
          _feedTabs('forYou', (_) {}),
          brightness: brightness,
        );
        expect(
          tester.widget<Text>(find.text('For You')).style!.color,
          colors.textPrimary,
        );
        expect(
          tester.widget<Text>(find.text('Following')).style!.color,
          colors.textSecondary,
        );
        final indicators = tester
            .widgetList<Container>(find.byType(Container))
            .where(
              (c) =>
                  (c.decoration as BoxDecoration?)?.color ==
                  colors.accentDefault,
            );
        expect(indicators, hasLength(1));
      });
    }

    testWidgets('tabs are 44 high with 10 px sides, the underline below', (
      tester,
    ) async {
      await pumpComponent(tester, _feedTabs('following', (_) {}));
      final label = tester.getRect(find.text('Following'));
      final next = tester.getRect(find.text('For You'));
      // 10 + label + 10 beside 10 + label + 10: the labels sit 20 apart.
      expect(next.left - label.right, 20);
      final tab = tester.getSize(
        find
            .ancestor(
              of: find.text('Following'),
              matching: find.byWidgetPredicate(
                (w) => w is SizedBox && w.height == 44,
              ),
            )
            .first,
      );
      expect(tab.height, 44);
      final underline = tester.getRect(
        find
            .byWidgetPredicate(
              (w) =>
                  w is Container &&
                  w.constraints?.maxWidth == 24 &&
                  w.constraints?.maxHeight == 3,
            )
            .first,
      );
      expect(underline.top, greaterThanOrEqualTo(label.bottom));
    });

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
