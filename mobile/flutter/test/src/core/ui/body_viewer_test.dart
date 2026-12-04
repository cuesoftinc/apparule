import 'package:apparule/src/core/ui/body_viewer.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/services.dart' show LogicalKeyboardKey;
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
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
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
      expect(find.byType(CircularProgressIndicator), findsNothing);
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
      expect(find.byType(CircularProgressIndicator), findsNothing);
    });

    testWidgets('every pill is a 44 px target', (tester) async {
      await tester.pumpApp(
        BodyViewer3D(
          modelSource: 'a.glb',
          ringsModelSource: 'r.glb',
          surfaceBuilder: _RecordingSurface().build,
        ),
      );
      for (final label in <String>[
        'Front',
        'Side',
        'Back',
        'Measurement Rings',
      ]) {
        final size = tester.getSize(
          find.ancestor(
            of: find.text(label),
            matching: find.byType(AnimatedContainer),
          ),
        );
        expect(size.height, greaterThanOrEqualTo(44), reason: label);
        expect(size.width, greaterThanOrEqualTo(44), reason: label);
      }
    });

    testWidgets('a pill shows hover and a focus ring and activates by key', (
      tester,
    ) async {
      final surface = _RecordingSurface();
      await tester.pumpApp(
        BodyViewer3D(modelSource: 'a.glb', surfaceBuilder: surface.build),
      );

      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: tester.getCenter(find.text('Side')));
      await tester.pump();
      final hovered = tester.widget<AnimatedContainer>(
        find.ancestor(
          of: find.text('Side'),
          matching: find.byType(AnimatedContainer),
        ),
      );
      expect((hovered.decoration! as BoxDecoration).border, isNotNull);
      expect(
        tester
            .widget<MouseRegion>(
              find
                  .descendant(
                    of: find.ancestor(
                      of: find.text('Side'),
                      matching: find.byType(FocusableActionDetector),
                    ),
                    matching: find.byType(MouseRegion),
                  )
                  .first,
            )
            .cursor,
        SystemMouseCursors.click,
      );
      await mouse.removePointer();

      // Tab reaches the first pill (Front), the next Tab the Side pill.
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      expect(
        find.byWidgetPredicate(
          (w) =>
              w is DecoratedBox &&
              w.decoration is BoxDecoration &&
              (w.decoration as BoxDecoration).border is Border &&
              ((w.decoration as BoxDecoration).border! as Border).top.width ==
                  2,
        ),
        findsOneWidget,
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(surface.specs.last.angle, BodyViewAngle.side);
    });

    testWidgets('a failure offers Retry, which builds a fresh surface', (
      tester,
    ) async {
      final surface = _RecordingSurface();
      await tester.pumpApp(
        BodyViewer3D(modelSource: 'a.glb', surfaceBuilder: surface.build),
      );
      surface.specs.last.onFailed();
      await tester.pump();

      await tester.tap(find.text('Retry'));
      await tester.pump();

      expect(find.byKey(const Key('surface')), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
    });
  });
}
