import 'package:apparule/l10n/generated/app_localizations.dart';
import 'package:apparule/l10n/generated/app_localizations_en.dart';
import 'package:apparule/src/features/capabilities/data/capabilities.dart';
import 'package:apparule/src/features/capabilities/presentation/capability_gate.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../helpers/capabilities_override.dart';
import '../../../../helpers/pump_app.dart';

Future<void> _pump(
  WidgetTester tester,
  Capability capability, {
  Capabilities? report,
  CapabilitySurface surface = CapabilitySurface.screen,
  bool create = false,
  bool confirmed = true,
  bool settled = true,
  bool reading = false,
}) => tester.pumpApp(
  CapabilityGate(
    capability: capability,
    surface: surface,
    create: create,
    child: const Text('the screen'),
  ),
  overrides: report == null && confirmed && settled && !reading
      ? const []
      : [
          capabilitiesAre(
            report,
            confirmed: confirmed,
            settled: settled,
            reading: reading,
          ),
        ],
);

final AppLocalizations _en = AppLocalizationsEn();

void main() {
  group('CapabilityGate', () {
    testWidgets('draws its child where every part is on', (tester) async {
      await _pump(tester, Capability.reels);
      await tester.pumpAndSettle();
      expect(find.text('the screen'), findsOneWidget);
      expect(find.text('Reels aren’t available yet'), findsNothing);
    });

    testWidgets('a reading gate draws its child while nothing is known', (
      tester,
    ) async {
      await _pump(tester, Capability.live, confirmed: false, settled: false);
      expect(find.text('the screen'), findsOneWidget);
    });

    testWidgets('a reading gate follows the cached answer', (tester) async {
      await _pump(
        tester,
        Capability.reels,
        report: const Capabilities(reels: false),
        confirmed: false,
      );
      await tester.pumpAndSettle();
      expect(find.text('the screen'), findsNothing);
      expect(find.text('Reels aren’t available yet'), findsOneWidget);
    });

    testWidgets('a create gate draws nothing until the server answers', (
      tester,
    ) async {
      await _pump(
        tester,
        Capability.reels,
        report: Capabilities.all,
        create: true,
        confirmed: false,
        settled: false,
      );
      expect(find.text('the screen'), findsNothing);
      expect(find.text('Reels aren’t available yet'), findsNothing);
    });

    testWidgets('a create gate fails closed when the server cannot be read', (
      tester,
    ) async {
      await _pump(
        tester,
        Capability.live,
        report: Capabilities.all,
        create: true,
        confirmed: false,
      );
      await tester.pumpAndSettle();
      expect(find.text('the screen'), findsNothing);
      expect(find.text('Couldn’t reach Apparule'), findsOneWidget);
      expect(find.text('Try Again'), findsOneWidget);
    });

    testWidgets('a create gate waits again while Try Again reads', (
      tester,
    ) async {
      await _pump(
        tester,
        Capability.live,
        report: Capabilities.all,
        create: true,
        confirmed: false,
        reading: true,
      );
      await tester.pump();
      expect(find.text('the screen'), findsNothing);
      expect(find.text('Couldn’t reach Apparule'), findsNothing);
      expect(find.text('Live isn’t available yet'), findsNothing);
    });

    testWidgets('a create gate never says off on a cached answer alone', (
      tester,
    ) async {
      await _pump(
        tester,
        Capability.live,
        report: const Capabilities(live: false),
        create: true,
        confirmed: false,
      );
      await tester.pumpAndSettle();
      expect(find.text('the screen'), findsNothing);
      expect(find.text('Live isn’t available yet'), findsNothing);
      expect(find.text('Couldn’t reach Apparule'), findsOneWidget);
    });

    testWidgets('a create gate opens once the server says the part is on', (
      tester,
    ) async {
      await _pump(tester, Capability.live, create: true);
      await tester.pumpAndSettle();
      expect(find.text('the screen'), findsOneWidget);
    });

    testWidgets('a create gate draws the quiet state where the part is off', (
      tester,
    ) async {
      await _pump(
        tester,
        Capability.live,
        report: const Capabilities(live: false),
        create: true,
      );
      await tester.pumpAndSettle();
      expect(find.text('the screen'), findsNothing);
      expect(find.text('Live isn’t available yet'), findsOneWidget);
    });

    testWidgets('a part that fails closed draws nothing while loading', (
      tester,
    ) async {
      // A reading gate (create left off) still waits for this session's yes.
      await _pump(
        tester,
        Capability.buyPromotion,
        report: Capabilities.all,
        confirmed: false,
        settled: false,
      );
      expect(find.text('the screen'), findsNothing);
      expect(find.text('Boosting posts isn’t available'), findsNothing);
    });

    testWidgets('a cached yes to buying opens nothing', (tester) async {
      await _pump(
        tester,
        Capability.buyPromotion,
        report: Capabilities.all,
        confirmed: false,
      );
      await tester.pumpAndSettle();
      expect(find.text('the screen'), findsNothing);
      expect(find.text('Couldn’t reach Apparule'), findsOneWidget);
    });

    testWidgets("this session's yes to buying opens the screen", (
      tester,
    ) async {
      await _pump(tester, Capability.buyPromotion, report: Capabilities.all);
      await tester.pumpAndSettle();
      expect(find.text('the screen'), findsOneWidget);
    });

    testWidgets('buying promotion off draws the quiet state', (tester) async {
      await _pump(
        tester,
        Capability.buyPromotion,
        report: const Capabilities(buyPromotion: false),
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
            '${capability.unavailableTitle(_en)} '
                    '${capability.unavailableBody(_en)}'
                .toLowerCase();
        expect(text, isNot(contains('soon')), reason: '$capability');
        expect(text, isNot(contains('coming')), reason: '$capability');
        // A part this deployment does not run yet says so; a store build
        // that may not sell promotion is promised nothing.
        if (capability == Capability.buyPromotion) {
          expect(text, isNot(contains('yet')));
        } else {
          expect(capability.unavailableTitle(_en), endsWith('yet'));
        }
      }
    });
  });
}
