import 'package:apparule/src/core/ui/body_viewer.dart';
import 'package:apparule/src/core/ui/local_glb.dart';
import 'package:apparule/src/features/body/domain/body_profile.dart';
import 'package:apparule/src/features/body/presentation/your_body_screen.dart';
import 'package:apparule/src/features/body/presentation/your_body_stage.dart';
import 'package:apparule/src/features/capabilities/data/capabilities.dart';
import 'package:apparule/src/features/tryon/presentation/try_on_body_stage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../helpers/capabilities_override.dart';
import '../../../helpers/pump_app.dart';
import '../../../helpers/pump_fit_screen.dart';

/// A body with a live model and no rendered views: what the API serves.
const BodyProfile _body = BodyProfile(
  heightCm: 172.7,
  torsoCm: 92.71,
  waistCm: 73.66,
  hipCm: 104.14,
  shoulderCm: 38.1,
  trouserLengthCm: 101.6,
  modelUrl: 'https://cdn.example/body.glb',
);

/// A surface that never says loaded or failed unless told: the page that
/// sat on "Fitting to your body" or a blank card.
class _Surfaces {
  final List<VoidCallback> fail = <VoidCallback>[];
  final List<VoidCallback> load = <VoidCallback>[];

  Widget body(BuildContext context, BodyViewerSurfaceSpec spec) {
    fail.add(spec.onFailed);
    load.add(spec.onLoaded);
    return const SizedBox.expand();
  }

  Widget stage(BuildContext context, TryOnStageSurfaceSpec spec) {
    fail.add(spec.onFailed);
    load.add(spec.onLoaded);
    return const SizedBox.expand();
  }
}

Future<void> _wait(WidgetTester tester, Duration duration) async {
  await tester.pump(duration);
  await tester.pump();
}

/// Times a silent view out, and checks its reason reached the error log.
Future<void> _timeOut(WidgetTester tester) async {
  await _wait(tester, kViewerLoadTimeout + const Duration(seconds: 1));
  final logged = tester.takeException();
  expect(logged, isA<GlbFailure>());
  expect('$logged', contains('timeout'));
}

void main() {
  group('every 3D view has the one failed state and never waits for ever', () {
    testWidgets('Measure: a silent body times out to why and Retry; Retry '
        'draws it again', (tester) async {
      final surfaces = _Surfaces();
      await tester.pumpApp(
        BodyViewer3D(modelSource: 'a.glb', surfaceBuilder: surfaces.body),
      );
      expect(find.byType(ViewerFailed), findsNothing);

      await _timeOut(tester);
      expect(find.byType(ViewerFailed), findsOneWidget);

      await tester.tap(find.text('Retry'));
      await tester.pump();
      expect(find.byType(ViewerFailed), findsNothing);
      expect(surfaces.fail, hasLength(2));

      surfaces.fail.last();
      await tester.pump();
      expect(find.byType(ViewerFailed), findsOneWidget);
    });

    testWidgets('Measure: a body that loads is never timed out', (
      tester,
    ) async {
      final surfaces = _Surfaces();
      await tester.pumpApp(
        BodyViewer3D(modelSource: 'a.glb', surfaceBuilder: surfaces.body),
      );
      surfaces.load.last();
      await _wait(tester, kViewerLoadTimeout * 2);
      expect(find.byType(ViewerFailed), findsNothing);
    });

    testWidgets('Try On: a fitted body that never draws shows why with '
        'Retry, not a blank card', (tester) async {
      final surfaces = _Surfaces();
      var failed = 0;
      await tester.pumpApp(
        TryOnBodyStage(
          glbUrl: 'https://cdn.example/fitted.glb',
          surfaceBuilder: surfaces.stage,
          onFailed: () => failed++,
        ),
      );
      await _timeOut(tester);
      expect(find.byType(ViewerFailed), findsOneWidget);
      expect(
        find.text('The 3D view could not be shown on this device.'),
        findsOneWidget,
      );
      expect(failed, 1);

      await tester.tap(find.text('Retry'));
      await tester.pump();
      expect(find.byType(ViewerFailed), findsNothing);
      surfaces.fail.last();
      await tester.pump();
      expect(find.byType(ViewerFailed), findsOneWidget);
      expect(failed, 2);
    });

    testWidgets('Your Body: a body with a model stands where no rendered '
        'views are served, and a silent one shows why with Retry', (
      tester,
    ) async {
      final surfaces = _Surfaces();
      await pumpFitScreen(
        tester,
        YourBodyScreen(
          profile: _body,
          surfaceBuilder: surfaces.body,
          onBack: () {},
          onRetake: () {},
          onTryLooks: () {},
        ),
        brightness: Brightness.light,
        platform: TargetPlatform.iOS,
        overrides: [capabilitiesAre(const Capabilities(bodyViews: false))],
      );
      await tester.pump();
      expect(find.byType(YourBodyStage), findsOneWidget);
      expect(surfaces.fail, hasLength(1));

      await _timeOut(tester);
      expect(find.byType(ViewerFailed), findsOneWidget);

      await tester.tap(find.text('Retry'));
      await tester.pump();
      expect(find.byType(ViewerFailed), findsNothing);
      expect(surfaces.fail, hasLength(2));
    });
  });
}
