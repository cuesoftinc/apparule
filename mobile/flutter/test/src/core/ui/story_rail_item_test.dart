import 'package:apparule/src/core/ui/story_rail_item.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../helpers/pump_app.dart';

void main() {
  group('StoryRailItem', () {
    testWidgets('renders the username and fires onTap', (tester) async {
      var taps = 0;
      await tester.pumpApp(
        Center(
          child: StoryRailItem(
            username: 'aisha.garba.atelier',
            onTap: () => taps++,
          ),
        ),
      );

      expect(find.text('aisha.garba.atelier'), findsOneWidget);

      await tester.tap(find.byType(StoryRailItem));
      await tester.pump();
      expect(taps, 1);
    });

    testWidgets('loading state renders the rotating ring (MI-8)', (
      tester,
    ) async {
      await tester.pumpApp(
        const Center(
          child: StoryRailItem(
            username: 'aisha.garba.atelier',
            state: StoryRailItemState.loading,
          ),
        ),
      );
      // The ring repeats — pump a fixed frame, never settle.
      await tester.pump(const Duration(milliseconds: 50));

      expect(tester.takeException(), isNull);
      expect(find.byType(StoryRailItem), findsOneWidget);
    });
  });
}
