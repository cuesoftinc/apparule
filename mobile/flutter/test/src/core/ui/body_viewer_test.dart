import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/ui/badge.dart';
import 'package:apparule/src/core/ui/body_viewer.dart';
import 'package:apparule/src/core/ui/chip.dart';
import 'package:apparule/src/core/ui/segmented_control.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../helpers/pump_app.dart';

/// Records what the platform surface was asked to draw; stands in for the
/// web view, which `flutter test` cannot host.
class _RecordingSurface {
  final List<BodyViewerSurfaceSpec> specs = <BodyViewerSurfaceSpec>[];

  Widget build(BuildContext context, BodyViewerSurfaceSpec spec) {
    specs.add(spec);
    return const SizedBox.expand(key: Key('surface'));
  }
}

void main() {
  group('BodyViewer3D', () {
    testWidgets('draws the model at the front angle with the HDRI', (
      tester,
    ) async {
      final surface = _RecordingSurface();
      await tester.pumpApp(
        BodyViewer3D(
          modelSource: 'assets/body/sample.glb',
          surfaceBuilder: surface.build,
        ),
      );

      expect(find.byKey(const Key('surface')), findsOneWidget);
      final spec = surface.specs.last;
      expect(spec.modelSource, 'assets/body/sample.glb');
      expect(spec.angle, BodyViewAngle.front);
      expect(spec.environmentImage, kBodyViewerHdriUrl);
      expect(find.byType(BodyFigureSkeleton), findsOneWidget);
    });

    testWidgets('its controls stay on one line inside the card on a phone', (
      tester,
    ) async {
      tester.view
        ..physicalSize = const Size(360, 800)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final surface = _RecordingSurface();
      await tester.pumpApp(
        BodyViewer3D(
          modelSource: 'a.glb',
          ringsModelSource: 'b.glb',
          surfaceBuilder: surface.build,
        ),
      );

      expect(tester.takeException(), isNull);
      final card = tester.getRect(find.byType(BodyViewer3D));
      for (final label in <String>['Front', 'Reset View']) {
        final rect = tester.getRect(find.text(label));
        expect(rect.bottom, lessThanOrEqualTo(card.bottom), reason: label);
        expect(rect.right, lessThanOrEqualTo(card.right), reason: label);
      }
      expect(
        tester.getRect(find.text('Reset View')).center.dy,
        closeTo(tester.getRect(find.text('Front')).center.dy, 2),
      );
    });

    testWidgets('the Side and Back presets re-aim the camera', (tester) async {
      final surface = _RecordingSurface();
      await tester.pumpApp(
        BodyViewer3D(modelSource: 'a.glb', surfaceBuilder: surface.build),
      );

      await tester.tap(find.text('Side'));
      await tester.pump();
      expect(surface.specs.last.angle, BodyViewAngle.side);
      expect(surface.specs.last.angle.theta, 90);

      await tester.tap(find.text('Back'));
      await tester.pump();
      expect(surface.specs.last.angle.theta, 180);
    });

    testWidgets('the rings toggle swaps to the rings model', (tester) async {
      final surface = _RecordingSurface();
      await tester.pumpApp(
        BodyViewer3D(
          modelSource: 'plain.glb',
          ringsModelSource: 'rings.glb',
          surfaceBuilder: surface.build,
        ),
      );

      await tester.tap(find.text('Measurement Rings'));
      await tester.pump();
      expect(surface.specs.last.modelSource, 'rings.glb');

      await tester.tap(find.text('Measurement Rings'));
      await tester.pump();
      expect(surface.specs.last.modelSource, 'plain.glb');
    });

    testWidgets('Reset View frames the front again and re-aims the camera', (
      tester,
    ) async {
      final surface = _RecordingSurface();
      await tester.pumpApp(
        BodyViewer3D(modelSource: 'a.glb', surfaceBuilder: surface.build),
      );
      await tester.tap(find.text('Back'));
      await tester.pump();
      await tester.tap(find.text('Reset View'));
      await tester.pump();
      expect(surface.specs.last.angle, BodyViewAngle.front);
      expect(surface.specs.last.resetCount, 1);
      await tester.tap(find.text('Reset View'));
      await tester.pump();
      expect(surface.specs.last.resetCount, 2);
    });

    testWidgets('no rings toggle without a rings model', (tester) async {
      await tester.pumpApp(
        BodyViewer3D(
          modelSource: 'a.glb',
          surfaceBuilder: _RecordingSurface().build,
        ),
      );
      expect(find.text('Measurement Rings'), findsNothing);
    });

    testWidgets('hides the spinner once loaded', (tester) async {
      final surface = _RecordingSurface();
      await tester.pumpApp(
        BodyViewer3D(modelSource: 'a.glb', surfaceBuilder: surface.build),
      );

      surface.specs.last.onLoaded();
      await tester.pump();
      expect(find.byType(BodyFigureSkeleton), findsNothing);
    });

    testWidgets('falls back to a banner when the viewer reports an error', (
      tester,
    ) async {
      final surface = _RecordingSurface();
      await tester.pumpApp(
        BodyViewer3D(modelSource: 'a.glb', surfaceBuilder: surface.build),
      );

      surface.specs.last.onFailed();
      await tester.pump();
      expect(
        find.text('The 3D body could not be shown on this device.'),
        findsOneWidget,
      );
      expect(find.byKey(const Key('surface')), findsNothing);
    });

    testWidgets('an angle change keeps the same surface and spinner state', (
      tester,
    ) async {
      final surface = _RecordingSurface();
      await tester.pumpApp(
        BodyViewer3D(modelSource: 'a.glb', surfaceBuilder: surface.build),
      );
      surface.specs.last.onLoaded();
      await tester.pump();
      final before = tester.element(find.byKey(const Key('surface')));

      await tester.tap(find.text('Side'));
      await tester.pump();

      expect(tester.element(find.byKey(const Key('surface'))), before);
      expect(find.byType(BodyFigureSkeleton), findsNothing);
    });

    testWidgets('the stage is a surface card with the 3D Preview tag', (
      tester,
    ) async {
      await tester.pumpApp(
        Align(
          alignment: Alignment.topCenter,
          child: BodyViewer3D(
            modelSource: 'a.glb',
            surfaceBuilder: _RecordingSurface().build,
          ),
        ),
      );
      final colors = Theme.of(
        tester.element(find.byType(BodyViewer3D)),
      ).extension<AppColors>()!;
      final stage = tester.widget<Container>(
        find
            .ancestor(
              of: find.byKey(const Key('surface')),
              matching: find.byWidgetPredicate(
                (w) =>
                    w is Container &&
                    w.decoration is BoxDecoration &&
                    (w.decoration! as BoxDecoration).color == colors.bgSurface,
              ),
            )
            .first,
      );
      expect(
        (stage.decoration! as BoxDecoration).borderRadius,
        BorderRadius.circular(20),
      );
      expect(tester.getSize(find.byType(BodyViewer3D)).height, 440);
      final tag = tester.widget<AppBadge>(find.byType(AppBadge));
      expect(tag.label, '3D Preview');
      expect(tag.kind, AppBadgeKind.preview3d);
    });

    testWidgets('the angle control marks the current angle selected', (
      tester,
    ) async {
      await tester.pumpApp(
        BodyViewer3D(
          modelSource: 'a.glb',
          surfaceBuilder: _RecordingSurface().build,
        ),
      );
      AppSegmentedControl<BodyViewAngle> control() =>
          tester.widget<AppSegmentedControl<BodyViewAngle>>(
            find.byType(AppSegmentedControl<BodyViewAngle>),
          );
      expect(control().selected, BodyViewAngle.front);
      await tester.tap(find.text('Back'));
      await tester.pump();
      expect(control().selected, BodyViewAngle.back);
    });

    testWidgets('the rings chip shows its selected state', (tester) async {
      await tester.pumpApp(
        BodyViewer3D(
          modelSource: 'a.glb',
          ringsModelSource: 'r.glb',
          surfaceBuilder: _RecordingSurface().build,
        ),
      );
      final rings = find.widgetWithText(AppChip, 'Measurement Rings');
      expect(tester.widget<AppChip>(rings).selected, isFalse);
      await tester.tap(find.text('Measurement Rings'));
      await tester.pump();
      expect(tester.widget<AppChip>(rings).selected, isTrue);
    });
  });
}
