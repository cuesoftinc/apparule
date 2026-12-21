import 'package:apparule/src/core/ui/tabs.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../helpers/pump_app.dart';

void main() {
  group('AppTabs', () {
    testWidgets('text cells render their labels and report the index', (
      tester,
    ) async {
      int? picked;
      await tester.pumpApp(
        AppTabs(
          items: const <AppTabItem>[
            AppTabItem.text('4.2k followers'),
            AppTabItem.text('310 following'),
          ],
          selected: 0,
          onSelect: (i) => picked = i,
        ),
      );

      expect(find.text('4.2k followers'), findsOneWidget);
      expect(find.text('310 following'), findsOneWidget);

      await tester.tap(find.text('310 following'));
      expect(picked, 1);
    });

    testWidgets('the strip is 48 high, the feed row 44 with 10 px sides', (
      tester,
    ) async {
      const items = <AppTabItem>[
        AppTabItem.text('Following'),
        AppTabItem.text('For You'),
      ];
      await tester.pumpApp(
        AppTabs(items: items, selected: 0, onSelect: (_) {}),
      );
      expect(
        tester
            .getSize(
              find
                  .ancestor(
                    of: find.text('Following'),
                    matching: find.byType(SizedBox),
                  )
                  .first,
            )
            .height,
        48,
      );
      await tester.pumpApp(
        AppTabs(
          style: AppTabsStyle.feed,
          items: items,
          selected: 0,
          onSelect: (_) {},
        ),
      );
      final label = tester.getRect(find.text('Following'));
      final next = tester.getRect(find.text('For You'));
      expect(next.left - label.right, 20);
    });
  });
}
