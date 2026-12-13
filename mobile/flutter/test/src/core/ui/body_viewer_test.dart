import 'package:apparule/src/core/ui/body_viewer.dart';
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

    testWidgets('each Front, Side, Back and Reset tap asks for its own view', (
      tester,
    ) async {
      final surface = _RecordingSurface();
      await tester.pumpApp(
        BodyViewer3D(modelSource: 'a.glb', surfaceBuilder: surface.build),
      );
      final seen = <(BodyViewAngle, int)>[];
      Future<void> tap(String label) async {
        await tester.tap(find.text(label));
        await tester.pump();
        seen.add((surface.specs.last.angle, surface.specs.last.resetCount));
      }

      await tap('Side');
      await tap('Back');
      await tap('Front');
      await tap('Back');
      await tap('Reset View');
      expect(seen, <(BodyViewAngle, int)>[
        (BodyViewAngle.side, 0),
        (BodyViewAngle.back, 0),
        (BodyViewAngle.front, 0),
        (BodyViewAngle.back, 0),
        (BodyViewAngle.front, 1),
      ]);
    });

    testWidgets('Reset View is the segmented control family, same height', (
      tester,
    ) async {
      await tester.pumpApp(
        BodyViewer3D(
          modelSource: 'a.glb',
          surfaceBuilder: _RecordingSurface().build,
        ),
      );
      expect(find.byType(AppSegmentedAction), findsOneWidget);
      expect(
        tester.getSize(find.byType(AppSegmentedAction)).height,
        tester.getSize(find.byType(AppSegmentedControl<BodyViewAngle>)).height,
      );
    });
  });

  group('bodyViewerAimScript', () {
    test('runs inside a function so every tap can run it again', () {
      // A web view evaluates scripts in one global scope: a top-level const
      // throws on its second run and the buttons go dead after the first tap.
      for (final angle in BodyViewAngle.values) {
        final script = bodyViewerAimScript(angle);
        expect(script, startsWith('(function () {'));
        expect(script, endsWith('})();'));
        expect(script, isNot(contains('const ')));
        expect(script, isNot(contains('let ')));
        expect(script, contains("'${angle.theta}deg 84deg auto'"));
        expect(script, contains("fieldOfView = '28deg'"));
        expect(script, isNot(contains('jumpCameraToGoal')));
      }
    });

    test('jumps the camera when motion is reduced', () {
      expect(
        bodyViewerAimScript(BodyViewAngle.side, instant: true),
        contains('v.jumpCameraToGoal();'),
      );
    });
  });
}
