import 'package:apparule/src/core/ui/badge.dart';
import 'package:apparule/src/core/ui/callout.dart';
import 'package:apparule/src/core/ui/fit_readout.dart';
import 'package:apparule/src/core/ui/try_on_stage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../helpers/pump_component.dart';

// The Figma callouts of frame 29:552.
const _callouts = <AppTryOnCallout>[
  AppTryOnCallout(
    title: 'Fits You',
    detail: 'Bust · 36.5 in',
    ring: Rect.fromLTWH(42, 96, 66, 10.5),
    leader: <Offset>[Offset(116, 134.6), Offset(174, 134.6), Offset(174, 99)],
    readoutOrigin: Offset(210, 70),
  ),
  AppTryOnCallout(
    title: 'Tight at Hips',
    detail: 'Hips · 41.0 in',
    fit: AppFit.tight,
    ring: Rect.fromLTWH(39.75, 178.5, 70.5, 10.5),
    leader: <Offset>[Offset(118, 217), Offset(174, 217), Offset(174, 263)],
    readoutOrigin: Offset(198, 234),
  ),
];

Widget _stage() =>
    const SizedBox(width: 353, child: AppTryOnStage(callouts: _callouts));

void main() {
  group('AppTryOnStage', () {
    for (final brightness in Brightness.values) {
      testWidgets('draws a read-out, ring and leader per callout '
          '(${brightness.name})', (tester) async {
        final colors = colorsOf(brightness);
        await pumpComponent(tester, _stage(), brightness: brightness);
        expect(find.byType(AppFitReadout), findsNWidgets(2));
        expect(find.byType(AppFitRing), findsNWidgets(2));
        expect(find.byType(AppLeader), findsNWidgets(2));
        expect(find.byType(AppTurntable), findsOneWidget);
        expect(find.text('Fits You'), findsOneWidget);
        expect(find.text('Tight at Hips'), findsOneWidget);
        expect(fillOf(colors.bgSurface), findsWidgets);
        final tag = tester.widget<AppBadge>(find.byType(AppBadge));
        expect(tag.label, 'Fit Preview');
        expect(tag.kind, AppBadgeKind.preview3d);
      });
    }

    testWidgets('only the tight region tints its ring', (tester) async {
      await pumpComponent(tester, _stage());
      final rings = tester
          .widgetList<AppFitRing>(find.byType(AppFitRing))
          .toList();
      expect(rings.map((r) => r.tinted), <bool>[false, true]);
    });

    testWidgets('is 400 px high and keeps read-outs inside the stage', (
      tester,
    ) async {
      await pumpComponent(tester, _stage());
      final stage = tester.getRect(find.byType(AppTryOnStage));
      expect(stage.height, 400);
      for (final readout in tester.widgetList(find.byType(AppFitReadout))) {
        final rect = tester.getRect(find.byWidget(readout));
        expect(rect.left, greaterThanOrEqualTo(stage.left));
        expect(rect.top, greaterThanOrEqualTo(stage.top));
        expect(rect.right, lessThanOrEqualTo(stage.right));
        expect(rect.bottom, lessThanOrEqualTo(stage.bottom));
      }
    });
  });
}
