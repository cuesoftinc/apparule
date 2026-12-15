import 'package:apparule/src/core/ui/body_viewer.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:model_viewer_plus/model_viewer_plus.dart';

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
  group('buildBodyModelViewer', () {
    test('lights every body with the one shared config', () {
      final widget =
          buildBodyModelViewer(
                src: 'file:///body.glb',
                alt: 'body',
                channel: 'Any',
                cameraOrbit: '0deg 84deg auto',
                onRunJs: (_) {},
                javascriptChannels: const <JavascriptChannel>{},
              )
              as ModelViewer;
      expect(widget.exposure, kBodyViewerExposure);
      expect(widget.shadowIntensity, kBodyViewerShadow);
      expect(widget.shadowSoftness, kBodyViewerShadowSoftness);
      expect(widget.environmentImage, kBodyViewerHdriUrl);
      expect(widget.relatedJs, contains("'tone-mapping', 'aces'"));
    });

    test('the same script lights both viewers, only the channel differs', () {
      final measure = bodyViewerScript('BodyViewer');
      final tryOn = bodyViewerScript('TryOnStage');
      expect(
        measure.replaceAll('BodyViewer', '_'),
        tryOn.replaceAll('TryOnStage', '_'),
      );
    });
  });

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

    testWidgets('a new angle re-aims the camera on the same surface', (
      tester,
    ) async {
      final surface = _RecordingSurface();
      Widget viewer(BodyViewAngle angle, {int reset = 0}) => BodyViewer3D(
        modelSource: 'a.glb',
        angle: angle,
        resetCount: reset,
        surfaceBuilder: surface.build,
      );
      await tester.pumpApp(viewer(BodyViewAngle.front));
      surface.specs.last.onLoaded();
      await tester.pump();
      final before = tester.element(find.byKey(const Key('surface')));

      await tester.pumpApp(viewer(BodyViewAngle.side));
      expect(surface.specs.last.angle, BodyViewAngle.side);
      expect(surface.specs.last.angle.theta, 90);
      await tester.pumpApp(viewer(BodyViewAngle.back));
      expect(surface.specs.last.angle.theta, 180);

      expect(tester.element(find.byKey(const Key('surface'))), before);
      expect(find.byType(BodyFigureSkeleton), findsNothing);
    });

    testWidgets('a new reset count reaches the surface', (tester) async {
      final surface = _RecordingSurface();
      Widget viewer(int reset) => BodyViewer3D(
        modelSource: 'a.glb',
        resetCount: reset,
        surfaceBuilder: surface.build,
      );
      await tester.pumpApp(viewer(0));
      expect(surface.specs.last.resetCount, 0);
      await tester.pumpApp(viewer(1));
      expect(surface.specs.last.resetCount, 1);
      await tester.pumpApp(viewer(2));
      expect(surface.specs.last.resetCount, 2);
    });

    testWidgets('a hand-turned body is reported', (tester) async {
      final surface = _RecordingSurface();
      var moved = 0;
      await tester.pumpApp(
        BodyViewer3D(
          modelSource: 'a.glb',
          surfaceBuilder: surface.build,
          onMoved: () => moved++,
        ),
      );
      surface.specs.last.onMoved!();
      expect(moved, 1);
    });

    testWidgets('it has no controls of its own: the screen owns them', (
      tester,
    ) async {
      await tester.pumpApp(
        BodyViewer3D(
          modelSource: 'a.glb',
          surfaceBuilder: _RecordingSurface().build,
        ),
      );
      expect(find.text('Front'), findsNothing);
      expect(find.text('Reset View'), findsNothing);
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
