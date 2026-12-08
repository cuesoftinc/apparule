import 'package:apparule/src/features/capabilities/data/capabilities.dart';
import 'package:apparule/src/features/capabilities/presentation/capability_gate.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../helpers/pump_app.dart';

Future<void> _pump(
  WidgetTester tester,
  Capability capability, {
  Capabilities? report,
  CapabilitySurface surface = CapabilitySurface.screen,
}) => tester.pumpApp(
  CapabilityGate(
    capability: capability,
    surface: surface,
    child: const Text('the screen'),
  ),
  overrides: report == null
      ? const []
      : [capabilitiesProvider.overrideWith((ref) async => report)],
);

void main() {
  group('CapabilityGate', () {
    testWidgets('draws its child where every part is on', (tester) async {
      await _pump(tester, Capability.reels);
      await tester.pumpAndSettle();
      expect(find.text('the screen'), findsOneWidget);
      expect(find.text('Reels aren’t available yet'), findsNothing);
    });

    testWidgets('draws its child while the report is still loading', (
      tester,
    ) async {
      await tester.pumpApp(
        const CapabilityGate(
          capability: Capability.live,
          child: Text('the screen'),
        ),
        overrides: [
          capabilitiesProvider.overrideWith(
            (ref) => Future<Capabilities>.delayed(
              const Duration(seconds: 30),
              () => const Capabilities(live: false),
            ),
          ),
        ],
      );
      expect(find.text('the screen'), findsOneWidget);
      await tester.pump(const Duration(seconds: 31));
    });

    testWidgets('a part that fails closed draws nothing while loading', (
      tester,
    ) async {
      await tester.pumpApp(
        const CapabilityGate(
          capability: Capability.buyPromotion,
          child: Text('the screen'),
        ),
        overrides: [
          capabilitiesProvider.overrideWith(
            (ref) => Future<Capabilities>.delayed(
              const Duration(seconds: 30),
              () => Capabilities.all,
            ),
          ),
        ],
      );
      expect(find.text('the screen'), findsNothing);
      expect(find.text('Boosting posts isn’t available'), findsNothing);
      await tester.pump(const Duration(seconds: 31));
      expect(find.text('the screen'), findsOneWidget);
    });

    testWidgets('buying promotion off draws the quiet state', (tester) async {
      await _pump(
        tester,
        Capability.buyPromotion,
        report: Capabilities.unreachable,
      );
      await tester.pumpAndSettle();
      expect(find.text('the screen'), findsNothing);
      expect(find.text('Boosting posts isn’t available'), findsOneWidget);
      expect(
        find.text('Your existing campaigns stay as they are.'),
        findsOneWidget,
      );
    });

    testWidgets('draws the quiet state, not the child, where the part is off', (
      tester,
    ) async {
      await _pump(
        tester,
        Capability.reels,
        report: const Capabilities(reels: false),
      );
      await tester.pumpAndSettle();
      expect(find.text('the screen'), findsNothing);
      expect(find.text('Reels aren’t available yet'), findsOneWidget);
      expect(find.text('Back to Home'), findsOneWidget);
    });

    testWidgets('gates each part on its own switch', (tester) async {
      await _pump(
        tester,
        Capability.uploadsImages,
        report: const Capabilities(live: false, reels: false),
      );
      await tester.pumpAndSettle();
      expect(find.text('the screen'), findsOneWidget);
    });

    testWidgets('a sheet draws the state with no button', (tester) async {
      await _pump(
        tester,
        Capability.adsMedia,
        report: const Capabilities(adsMedia: false),
        surface: CapabilitySurface.sheet,
      );
      await tester.pumpAndSettle();
      expect(find.text('Ads aren’t available yet'), findsOneWidget);
      expect(find.text('Back to Home'), findsNothing);
    });

    testWidgets('a tab draws the state without a header', (tester) async {
      await _pump(
        tester,
        Capability.reels,
        report: const Capabilities(reels: false),
        surface: CapabilitySurface.tab,
      );
      await tester.pumpAndSettle();
      expect(find.text('Reels aren’t available yet'), findsOneWidget);
      expect(find.text('Back'), findsNothing);
    });
  });

  group('copy', () {
    test('says it plainly and never promises a date', () {
      for (final capability in Capability.values) {
        final text =
            '${capability.unavailableTitle} ${capability.unavailableBody}'
                .toLowerCase();
        expect(text, isNot(contains('soon')), reason: '$capability');
        expect(text, isNot(contains('coming')), reason: '$capability');
        // A part this deployment does not run yet says so; a store build
        // that may not sell promotion is promised nothing.
        if (capability == Capability.buyPromotion) {
          expect(text, isNot(contains('yet')));
        } else {
          expect(capability.unavailableTitle, endsWith('yet'));
        }
      }
    });
  });
}
