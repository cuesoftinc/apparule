import 'dart:async';

import 'package:apparule/src/core/ui/callout.dart';
import 'package:apparule/src/core/ui/fit_readout.dart';
import 'package:apparule/src/core/ui/swatch.dart';
import 'package:apparule/src/core/ui/try_on_stage.dart';
import 'package:apparule/src/features/body/data/body_repository.dart';
import 'package:apparule/src/features/body/data/body_repository_fake.dart';
import 'package:apparule/src/features/body/domain/body_profile.dart';
import 'package:apparule/src/features/body/presentation/fit_screen_frame.dart';
import 'package:apparule/src/features/tryon/data/try_on_repository.dart';
import 'package:apparule/src/features/tryon/data/try_on_repository_fake.dart';
import 'package:apparule/src/features/tryon/domain/try_on_look.dart';
import 'package:apparule/src/features/tryon/presentation/try_on_screen.dart';
import 'package:apparule/src/features/tryon/presentation/try_on_stage_android.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart' show Override;

import '../../../../helpers/pump_component.dart' show colorsOf;
import '../../../../helpers/pump_fit_screen.dart';

class _PendingLook extends TryOnRepositoryFake {
  final Completer<TryOnLook> completer = Completer<TryOnLook>();

  @override
  Future<TryOnLook> look(String postId) => completer.future;
}

class _BrokenLook extends TryOnRepositoryFake {
  int calls = 0;

  @override
  Future<TryOnLook> look(String postId) async {
    calls++;
    throw StateError('offline');
  }
}

class _FailingSave extends TryOnRepositoryFake {
  @override
  Future<void> saveLook({
    required String postId,
    String? fabricId,
    String? colourId,
  }) async => throw StateError('offline');
}

List<Override> _with(
  TryOnRepository tryOn, {
  BodyRepository body = const BodyRepositoryFake(),
}) => <Override>[
  tryOnRepositoryProvider.overrideWithValue(tryOn),
  bodyRepositoryProvider.overrideWithValue(body),
];

Future<void> _pump(
  WidgetTester tester, {
  required Brightness brightness,
  required TargetPlatform platform,
  TryOnRepository? tryOn,
  BodyRepository body = const BodyRepositoryFake(),
  VoidCallback? onBack,
  VoidCallback? onOrder,
  VoidCallback? onTakeMeasurements,
}) => pumpFitScreen(
  tester,
  TryOnScreen(
    postId: 'p1',
    onBack: onBack ?? () {},
    onOrder: onOrder ?? () {},
    onTakeMeasurements: onTakeMeasurements ?? () {},
  ),
  brightness: brightness,
  platform: platform,
  overrides: _with(tryOn ?? TryOnRepositoryFake(), body: body),
);

void main() {
  for (final platform in <TargetPlatform>[
    TargetPlatform.iOS,
    TargetPlatform.android,
  ]) {
    for (final brightness in Brightness.values) {
      final name = '${platform.name} ${brightness.name}';
      final ios = platform == TargetPlatform.iOS;

      group('TryOnScreen ($name)', () {
        testWidgets('draws every line of the Figma frame', (tester) async {
          await _pump(tester, brightness: brightness, platform: platform);
          expect(tester.takeException(), isNull);
          for (final text in <String>[
            'Ade Couture · Lagos',
            'Ankara Mermaid Dress',
            'Save',
            'Fit Preview',
            'Bust · 36.5 in',
            'Waist · 29.0 in',
            'Hips · 41.0 in',
            'Tight at Hips',
            'Size 12 · Custom Hips',
            'Made to measure adds 1.0 in at the hips.',
            'Fabric',
            'Ankara',
            'Aso Oke',
            'Lace',
            'Colour',
            'Indigo Mist',
            'Ready in 14 days',
            '₦148,000',
            'Order Made to Measure',
          ]) {
            expect(find.text(text), findsOneWidget, reason: text);
          }
          expect(find.text('Fits You'), findsNWidgets(2));
          expect(find.text('Try On'), findsNothing);
        });

        testWidgets('is drawn on the ground colour', (tester) async {
          await _pump(tester, brightness: brightness, platform: platform);
          expect(
            tester.widget<Scaffold>(find.byType(Scaffold)).backgroundColor,
            colorsOf(brightness).bgGround,
          );
        });

        testWidgets('the stage follows the platform frame', (tester) async {
          await _pump(tester, brightness: brightness, platform: platform);
          if (ios) {
            expect(
              tester.getSize(find.byType(AppTryOnStage)),
              const Size(353, 400),
            );
            expect(find.byType(TryOnStageAndroid), findsNothing);
          } else {
            expect(
              tester.getSize(find.byType(TryOnStageAndroid)),
              const Size(372, 500),
            );
            expect(find.byType(AppTryOnStage), findsNothing);
          }
        });

        testWidgets('only the hips are tight, tinted and orange', (
          tester,
        ) async {
          await _pump(tester, brightness: brightness, platform: platform);
          final readouts = tester
              .widgetList<AppFitReadout>(find.byType(AppFitReadout))
              .toList();
          expect(readouts.map((r) => r.fit), <AppFit>[
            AppFit.fits,
            AppFit.fits,
            AppFit.tight,
          ]);
          final rings = tester
              .widgetList<AppFitRing>(find.byType(AppFitRing))
              .toList();
          expect(rings.map((r) => r.tinted), <bool>[false, false, true]);
        });

        testWidgets('choosing a fabric and a colour updates the selection', (
          tester,
        ) async {
          await _pump(tester, brightness: brightness, platform: platform);
          bool selected(String label) => tester
              .widget<AppSwatch>(
                find.byWidgetPredicate(
                  (w) => w is AppSwatch && w.semanticLabel == label,
                ),
              )
              .selected;
          expect(selected('Ankara'), isTrue);
          expect(selected('Indigo Mist'), isTrue);
          await tester.tap(find.text('Lace'));
          await tester.tap(find.bySemanticsLabel('Rose Dust'));
          await tester.pump();
          expect(selected('Lace'), isTrue);
          expect(selected('Ankara'), isFalse);
          expect(selected('Rose Dust'), isTrue);
          expect(find.text('Rose Dust'), findsOneWidget);
          expect(find.text('Indigo Mist'), findsNothing);
        });

        testWidgets('Save keeps the choice and says so', (tester) async {
          final repo = TryOnRepositoryFake();
          await _pump(
            tester,
            brightness: brightness,
            platform: platform,
            tryOn: repo,
          );
          await tester.tap(find.text('Lace'));
          await tester.tap(find.bySemanticsLabel('Sage Mist'));
          await tester.tap(find.text('Save'));
          await tester.pump();
          await tester.pump();
          expect(repo.saved.single, (
            postId: 'p1',
            fabricId: 'lace',
            colourId: 'sage',
          ));
          expect(find.text('Look saved'), findsOneWidget);
        });

        testWidgets('a failed Save toasts and keeps the screen', (
          tester,
        ) async {
          await _pump(
            tester,
            brightness: brightness,
            platform: platform,
            tryOn: _FailingSave(),
          );
          await tester.tap(find.text('Save'));
          await tester.pump();
          await tester.pump();
          expect(find.text('Look saved'), findsNothing);
          expect(find.byType(SnackBar), findsOneWidget);
          expect(find.text('Order Made to Measure'), findsOneWidget);
        });

        testWidgets('Order and Back call out', (tester) async {
          final calls = <String>[];
          await _pump(
            tester,
            brightness: brightness,
            platform: platform,
            onBack: () => calls.add('back'),
            onOrder: () => calls.add('order'),
          );
          await tester.tap(find.text('Order Made to Measure'));
          await tester.tap(find.bySemanticsLabel('Back').first);
          expect(calls, <String>['order', 'back']);
        });

        testWidgets('loading mirrors the loaded layout', (tester) async {
          final pending = _PendingLook();
          await _pump(
            tester,
            brightness: brightness,
            platform: platform,
            tryOn: pending,
          );
          expect(find.byType(FitBone), findsWidgets);
          expect(find.text('Save'), findsNothing);
          expect(find.byType(AppFitReadout), findsNothing);
          pending.completer.complete(TryOnRepositoryFake.figmaLook('p1'));
          await tester.pump();
          await tester.pump();
          expect(find.byType(FitBone), findsNothing);
          expect(find.byType(AppFitReadout), findsNWidgets(3));
        });

        testWidgets('no body asks for measurements first', (tester) async {
          final calls = <String>[];
          await _pump(
            tester,
            brightness: brightness,
            platform: platform,
            body: const BodyRepositoryFake(body: null),
            onTakeMeasurements: () => calls.add('measure'),
          );
          expect(find.text('No 3D body yet'), findsOneWidget);
          expect(
            find.text('Build your 3D body first, then try looks on it.'),
            findsOneWidget,
          );
          expect(find.byType(AppFitReadout), findsNothing);
          await tester.tap(find.text('Take Measurements'));
          expect(calls, <String>['measure']);
        });

        testWidgets('a failed load shows Try Again, which reloads', (
          tester,
        ) async {
          final repo = _BrokenLook();
          await _pump(
            tester,
            brightness: brightness,
            platform: platform,
            tryOn: repo,
          );
          expect(find.text('This look could not be loaded.'), findsOneWidget);
          await tester.tap(find.text('Try Again'));
          await tester.pump();
          await tester.pump();
          expect(repo.calls, 2);
        });
      });
    }
  }

  group('TryOnScreen reads the fit off the customer body', () {
    testWidgets('a smaller body fits everywhere', (tester) async {
      await _pump(
        tester,
        brightness: Brightness.light,
        platform: TargetPlatform.iOS,
        body: const BodyRepositoryFake(
          body: BodyProfile(
            heightCm: 165,
            torsoCm: 88,
            waistCm: 70,
            hipCm: 96,
            shoulderCm: 36,
            trouserLengthCm: 98,
          ),
        ),
      );
      expect(find.text('Fits You'), findsNWidgets(3));
      expect(find.text('Tight at Hips'), findsNothing);
      expect(find.text('Hips · 37.8 in'), findsOneWidget);
    });

    testWidgets('a men body reads the chest', (tester) async {
      await _pump(
        tester,
        brightness: Brightness.light,
        platform: TargetPlatform.iOS,
        body: const BodyRepositoryFake(
          body: BodyProfile(
            heightCm: 180,
            torsoCm: 101.6,
            torsoRegion: BodyRegion.chest,
            waistCm: 70,
            hipCm: 96,
            shoulderCm: 47,
            trouserLengthCm: 104,
          ),
        ),
      );
      expect(find.text('Tight at Chest'), findsOneWidget);
      expect(find.text('Chest · 40.0 in'), findsOneWidget);
      expect(find.textContaining('Bust'), findsNothing);
    });
  });

  group('TryOnScreen on a small phone', () {
    testWidgets('scrolls and scales without overflowing', (tester) async {
      await _pump(
        tester,
        brightness: Brightness.light,
        platform: TargetPlatform.android,
      );
      tester.view.physicalSize = const Size(320, 568);
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(find.text('Order Made to Measure'), findsOneWidget);
    });
  });
}
