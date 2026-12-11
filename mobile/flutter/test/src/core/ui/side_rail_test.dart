import 'dart:ui' show Tristate;

import 'package:apparule/src/core/ui/adaptive/adaptive_spec.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/core/ui/side_rail.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../helpers/pump_component.dart';

const Map<AdaptiveDestination, String> _labels = <AdaptiveDestination, String>{
  AdaptiveDestination.home: 'Home',
  AdaptiveDestination.discover: 'Discover',
  AdaptiveDestination.measure: 'Measure',
  AdaptiveDestination.reels: 'Reels',
  AdaptiveDestination.messages: 'Messages',
  AdaptiveDestination.notifications: 'Notifications',
  AdaptiveDestination.create: 'Create',
  AdaptiveDestination.you: 'You',
};

void main() {
  for (final brightness in Brightness.values) {
    group('AppSideRail (${brightness.name} ios)', () {
      Future<void> pump(
        WidgetTester tester, {
        AdaptiveDestination? active = AdaptiveDestination.home,
        bool unread = false,
        ValueChanged<AdaptiveDestination>? onSelect,
      }) => pumpComponent(
        tester,
        AppSideRail(
          active: active,
          messagesUnread: unread,
          notificationsUnread: unread,
          onSelect: onSelect ?? (_) {},
        ),
        brightness: brightness,
        platform: TargetPlatform.iOS,
        size: const Size(744, 1133),
        alignment: Alignment.centerLeft,
      );

      testWidgets('a tap reports each item', (tester) async {
        final picked = <AdaptiveDestination>[];
        await pump(
          tester,
          active: AdaptiveDestination.discover,
          onSelect: picked.add,
        );
        for (final label in _labels.values) {
          await tester.tap(find.bySemanticsLabel(label));
        }
        expect(picked, _labels.keys);
      });

      testWidgets('the active item is selected', (tester) async {
        await pump(tester, active: AdaptiveDestination.discover);
        final active = tester.getSemantics(find.bySemanticsLabel('Discover'));
        expect(active.flagsCollection.isSelected, Tristate.isTrue);
        final other = tester.getSemantics(find.bySemanticsLabel('Home'));
        expect(other.flagsCollection.isSelected, Tristate.isFalse);
      });

      testWidgets('unread Messages and Notifications read as unread', (
        tester,
      ) async {
        await pump(tester, unread: true);
        for (final label in <String>['Messages', 'Notifications']) {
          expect(
            tester.getSemantics(find.bySemanticsLabel(label)).value,
            'unread',
          );
        }
        expect(
          tester.getSemantics(find.bySemanticsLabel('Home')).value,
          isEmpty,
        );
      });
    });
  }
}
