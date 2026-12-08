import 'package:apparule/src/core/ui/fit_readout.dart';
import 'package:apparule/src/core/ui/try_on_stage.dart';
import 'package:apparule/src/features/body/data/body_repository.dart';
import 'package:apparule/src/features/body/data/body_repository_fake.dart';
import 'package:apparule/src/features/body/domain/body_profile.dart';
import 'package:apparule/src/features/capabilities/data/capabilities.dart';
import 'package:apparule/src/features/tryon/data/try_on_repository.dart';
import 'package:apparule/src/features/tryon/data/try_on_repository_fake.dart';
import 'package:apparule/src/features/tryon/domain/try_on_look.dart';
import 'package:apparule/src/features/tryon/presentation/try_on_screen.dart';
import 'package:apparule/src/features/tryon/presentation/try_on_stage_android.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../helpers/capabilities_override.dart';
import '../../../../helpers/pump_fit_screen.dart';

/// A look as the API serves it for a real post: no draped render, and only
/// what the designer described.
class _Served extends TryOnRepositoryFake {
  _Served({
    this.fitPoints = const <TryOnFitPoint>[],
    this.fabrics = const <TryOnFabric>[],
    this.renderUrl,
  });

  final List<TryOnFitPoint> fitPoints;
  final List<TryOnFabric> fabrics;
  final String? renderUrl;

  @override
  Future<TryOnLook> look(String postId) async => TryOnLook(
    id: postId,
    designer: 'Ade Couture',
    city: '',
    title: 'Mermaid dress',
    fabrics: fabrics,
    colours: const <TryOnColour>[],
    fitPoints: fitPoints,
    sizeLabel: '',
    sizeNote: '',
    leadDays: 14,
    renderUrl: renderUrl,
  );
}

const List<TryOnFitPoint> _hipsAndWaist = <TryOnFitPoint>[
  TryOnFitPoint(region: BodyRegion.waist, garmentMaxCm: 75),
  TryOnFitPoint(region: BodyRegion.hips, garmentMaxCm: 102),
];

Future<void> _pump(
  WidgetTester tester, {
  required TryOnRepository tryOn,
  required bool rendersServed,
  TargetPlatform platform = TargetPlatform.iOS,
}) async {
  await pumpFitScreen(
    tester,
    TryOnScreen(postId: 'p1', onBack: () {}, onOrder: () {}),
    brightness: Brightness.light,
    platform: platform,
    overrides: [
      tryOnRepositoryProvider.overrideWithValue(tryOn),
      bodyRepositoryProvider.overrideWithValue(const BodyRepositoryFake()),
      capabilitiesAre(Capabilities(tryOnRender: rendersServed)),
    ],
  );
  // A served render shimmers while it loads: pump frames, not settle.
  for (var i = 0; i < 4; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void _expectNoStage() {
  expect(find.byType(AppTryOnStage), findsNothing);
  expect(find.byType(TryOnStageAndroid), findsNothing);
  expect(find.text('Fit Preview'), findsNothing);
}

void main() {
  for (final platform in <TargetPlatform>[
    TargetPlatform.iOS,
    TargetPlatform.android,
  ]) {
    group('Try On where the server serves no render (${platform.name})', () {
      testWidgets('a look with a render draws no stage while the server says '
          'renders are off; the fit reads as a list', (tester) async {
        await _pump(
          tester,
          tryOn: TryOnRepositoryFake(),
          rendersServed: false,
          platform: platform,
        );
        _expectNoStage();
        expect(find.byType(AppFitReadout), findsNWidgets(3));
        expect(find.text('Tight at Hips'), findsOneWidget);
        expect(find.text('Hips · 41.0 in'), findsOneWidget);
        expect(find.text('Waist · 29.0 in'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });

      testWidgets('renders on but none stored: still no stage over an empty '
          'slot', (tester) async {
        await _pump(
          tester,
          tryOn: _Served(fitPoints: _hipsAndWaist),
          rendersServed: true,
          platform: platform,
        );
        _expectNoStage();
        expect(find.byType(AppFitReadout), findsNWidgets(2));
        expect(find.text('Fits You'), findsOneWidget);
        expect(find.text('Tight at Hips'), findsOneWidget);
      });

      testWidgets('a look with nothing to try says so, and offers no Save', (
        tester,
      ) async {
        await _pump(
          tester,
          tryOn: _Served(),
          rendersServed: false,
          platform: platform,
        );
        _expectNoStage();
        expect(find.byType(AppFitReadout), findsNothing);
        expect(find.text('No fit read for this look yet'), findsOneWidget);
        expect(find.text('Save'), findsNothing);
        expect(find.text('Fabric'), findsNothing);
        expect(find.text('Colour'), findsNothing);
        expect(find.text('Order Made to Measure'), findsOneWidget);
      });

      testWidgets('Save shows once the look offers a fabric to choose', (
        tester,
      ) async {
        await _pump(
          tester,
          tryOn: _Served(
            fabrics: const <TryOnFabric>[TryOnFabric(id: 'lace', name: 'Lace')],
          ),
          rendersServed: false,
          platform: platform,
        );
        expect(find.text('Save'), findsOneWidget);
        expect(find.text('Lace'), findsOneWidget);
      });

      testWidgets('the stage returns, without a release, once the server '
          'serves renders and the look has one', (tester) async {
        await _pump(
          tester,
          tryOn: _Served(
            fitPoints: _hipsAndWaist,
            renderUrl: '/demo/try-on-render.jpg',
          ),
          rendersServed: true,
          platform: platform,
        );
        expect(
          find.byType(
            platform == TargetPlatform.iOS ? AppTryOnStage : TryOnStageAndroid,
          ),
          findsOneWidget,
        );
        expect(find.text('Fit Preview'), findsOneWidget);
      });
    });
  }

  group('TryOnLook.offersTryOn', () {
    TryOnLook look({
      List<TryOnFitPoint> fit = const <TryOnFitPoint>[],
      List<TryOnColour> colours = const <TryOnColour>[],
      String? render,
    }) => TryOnLook(
      id: 'p1',
      designer: 'Ade',
      city: '',
      title: 'Dress',
      fabrics: const <TryOnFabric>[],
      colours: colours,
      fitPoints: fit,
      sizeLabel: '',
      sizeNote: '',
      leadDays: 0,
      renderUrl: render,
    );

    test('nothing to try without a served render, a fit point or an '
        'option', () {
      expect(look().offersTryOn(rendersServed: true), isFalse);
      expect(
        look(render: '/r.jpg').offersTryOn(rendersServed: false),
        isFalse,
      );
      expect(look(render: '/r.jpg').offersTryOn(rendersServed: true), isTrue);
      expect(
        look(fit: _hipsAndWaist).offersTryOn(rendersServed: false),
        isTrue,
      );
      expect(
        look(
          colours: const <TryOnColour>[
            TryOnColour(id: 'rose', name: 'Rose', tone: GarmentTone.rose),
          ],
        ).offersTryOn(rendersServed: false),
        isTrue,
      );
    });
  });
}
