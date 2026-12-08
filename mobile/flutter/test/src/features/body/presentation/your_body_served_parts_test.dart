import 'package:apparule/src/core/data/height_unit_controller.dart';
import 'package:apparule/src/core/ui/angle_thumb.dart';
import 'package:apparule/src/core/ui/body_viewer.dart';
import 'package:apparule/src/core/ui/photo_slot.dart';
import 'package:apparule/src/core/ui/segmented_control.dart';
import 'package:apparule/src/core/ui/stat.dart';
import 'package:apparule/src/features/body/data/body_repository.dart';
import 'package:apparule/src/features/body/data/body_repository_fake.dart';
import 'package:apparule/src/features/body/domain/body_profile.dart';
import 'package:apparule/src/features/body/presentation/your_body_screen.dart';
import 'package:apparule/src/features/body/presentation/your_body_stage.dart';
import 'package:apparule/src/features/capabilities/data/capabilities.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../helpers/capabilities_override.dart';
import '../../../../helpers/pump_fit_screen.dart';

/// The body as the API serves it today: the measurements, no views.
const BodyProfile _served = BodyProfile(
  heightCm: 172.7,
  torsoCm: 92.71,
  waistCm: 73.66,
  hipCm: 104.14,
  shoulderCm: 38.1,
  trouserLengthCm: 101.6,
);

Future<void> _pump(
  WidgetTester tester, {
  required BodyProfile body,
  required bool viewsServed,
  TargetPlatform platform = TargetPlatform.iOS,
}) async {
  await pumpFitScreen(
    tester,
    YourBodyScreen(onBack: () {}, onRetake: () {}, onTryLooks: () {}),
    brightness: Brightness.light,
    platform: platform,
    overrides: [
      bodyRepositoryProvider.overrideWithValue(BodyRepositoryFake(body: body)),
      deviceRegionProvider.overrideWithValue('US'),
      capabilitiesAre(Capabilities(bodyViews: viewsServed)),
    ],
  );
  // The figure's picture shimmers while it loads: pump frames, not settle.
  for (var i = 0; i < 4; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void _expectNoStage() {
  expect(find.byType(YourBodyStage), findsNothing);
  expect(find.byType(AppSegmentedControl<BodyViewAngle>), findsNothing);
  expect(find.byType(AppAngleThumb), findsNothing);
  expect(find.byType(AppPhotoSlot), findsNothing);
  expect(find.text('3D Preview'), findsNothing);
  expect(find.text('Front'), findsNothing);
}

void main() {
  for (final platform in <TargetPlatform>[
    TargetPlatform.iOS,
    TargetPlatform.android,
  ]) {
    group('Your Body where the server serves no views (${platform.name})', () {
      testWidgets('a served body with no views draws no angle switch or '
          'thumbs; bust, waist and hips stay as stats', (tester) async {
        await _pump(
          tester,
          body: _served,
          viewsServed: true,
          platform: platform,
        );
        _expectNoStage();
        for (final text in <String>[
          'Bust',
          '36.5 in',
          'Waist',
          '29.0 in',
          'Hips',
          '41.0 in',
          'Shoulder',
          'Trouser Length',
        ]) {
          expect(find.text(text), findsOneWidget, reason: text);
        }
        expect(find.byType(AppStat), findsNWidgets(6));
        expect(tester.takeException(), isNull);
      });

      testWidgets('views the body has stay hidden while the server says body '
          'views are off', (tester) async {
        await _pump(
          tester,
          body: BodyRepositoryFake.figmaBody,
          viewsServed: false,
          platform: platform,
        );
        _expectNoStage();
        expect(find.text('36.5 in'), findsOneWidget);
      });

      testWidgets('the stage returns, without a release, once the server '
          'serves views and the body has one', (tester) async {
        await _pump(
          tester,
          body: BodyRepositoryFake.figmaBody,
          viewsServed: true,
          platform: platform,
        );
        expect(find.byType(YourBodyStage), findsOneWidget);
        expect(
          find.byType(AppSegmentedControl<BodyViewAngle>),
          findsOneWidget,
        );
        expect(find.byType(AppAngleThumb), findsNWidgets(2));
      });
    });
  }

  test('a body has views with a render or a model, none with neither', () {
    expect(_served.hasViews, isFalse);
    expect(BodyRepositoryFake.figmaBody.hasViews, isTrue);
    expect(
      const BodyProfile(
        heightCm: 170,
        torsoCm: 90,
        waistCm: 70,
        hipCm: 100,
        shoulderCm: 38,
        trouserLengthCm: 100,
        modelUrl: 'https://cdn.example/body.glb',
      ).hasViews,
      isTrue,
    );
  });
}
