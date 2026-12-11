import 'dart:async';

import 'package:apparule/src/core/data/height_unit_controller.dart';
import 'package:apparule/src/core/theme/tokens/layout_tokens.dart';
import 'package:apparule/src/core/ui/angle_thumb.dart';
import 'package:apparule/src/core/ui/badge.dart';
import 'package:apparule/src/core/ui/body_viewer.dart';
import 'package:apparule/src/core/ui/photo_slot.dart';
import 'package:apparule/src/core/ui/segmented_control.dart';
import 'package:apparule/src/core/ui/stat.dart';
import 'package:apparule/src/core/utils/height_unit.dart';
import 'package:apparule/src/features/body/data/body_repository.dart';
import 'package:apparule/src/features/body/data/body_repository_fake.dart';
import 'package:apparule/src/features/body/domain/body_profile.dart';
import 'package:apparule/src/features/body/presentation/fit_screen_frame.dart';
import 'package:apparule/src/features/body/presentation/your_body_screen.dart';
import 'package:apparule/src/features/body/presentation/your_body_stage.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart' show Override;
import 'package:shared_preferences/shared_preferences.dart';

import '../../../../helpers/pump_component.dart' show colorsOf;
import '../../../../helpers/pump_fit_screen.dart';

class _ThrowingBody implements BodyRepository {
  int calls = 0;

  @override
  Future<BodyProfile?> currentBody() async {
    calls++;
    throw StateError('offline');
  }

  @override
  Future<Body3DModel?> body3d() async => null;
}

class _PendingBody implements BodyRepository {
  final Completer<BodyProfile?> completer = Completer<BodyProfile?>();

  @override
  Future<BodyProfile?> currentBody() => completer.future;

  @override
  Future<Body3DModel?> body3d() async => null;
}

List<Override> _with(BodyRepository repo) => <Override>[
  bodyRepositoryProvider.overrideWithValue(repo),
];

Future<void> _pump(
  WidgetTester tester, {
  required Brightness brightness,
  required TargetPlatform platform,
  BodyRepository repo = const BodyRepositoryFake(),
  VoidCallback? onBack,
  VoidCallback? onRetake,
  VoidCallback? onTryLooks,
  BodyViewerSurfaceBuilder? surfaceBuilder,
  String? region,
}) => pumpFitScreen(
  tester,
  YourBodyScreen(
    onBack: onBack ?? () {},
    onRetake: onRetake ?? () {},
    onTryLooks: onTryLooks ?? () {},
    surfaceBuilder: surfaceBuilder ?? modelViewerSurface,
  ),
  brightness: brightness,
  platform: platform,
  overrides: <Override>[
    ..._with(repo),
    deviceRegionProvider.overrideWithValue(region ?? 'US'),
  ],
);

void main() {
  for (final platform in <TargetPlatform>[
    TargetPlatform.iOS,
    TargetPlatform.android,
  ]) {
    for (final brightness in Brightness.values) {
      final name = '${platform.name} ${brightness.name}';

      group('YourBodyScreen ($name)', () {
        testWidgets('draws every line of the Figma frame', (tester) async {
          await _pump(tester, brightness: brightness, platform: platform);
          expect(tester.takeException(), isNull);
          for (final text in <String>[
            'Built from Your 2 Photos',
            'Your 3D Body',
            'Retake',
            '3D Preview',
            'Bust',
            '36.5 in',
            'Waist',
            '29.0 in',
            'Hips',
            '41.0 in',
            'Height',
            '5 ft 8 in',
            'Shoulder',
            '15.0 in',
            'Trouser Length',
            '40.0 in',
            'Within 0.6 in',
            'Fit read from your photos and height.',
            'Try Looks on Your Body',
            'Front',
          ]) {
            expect(find.text(text), findsOneWidget, reason: text);
          }
          // One bar title on both platforms: the heading; no small title.
          expect(find.text('Your Body'), findsNothing);
          final tag = tester.widget<AppBadge>(
            find.widgetWithText(AppBadge, '3D Preview'),
          );
          expect(tag.kind, AppBadgeKind.preview3d);
        });

        testWidgets('is drawn on the ground colour', (tester) async {
          await _pump(tester, brightness: brightness, platform: platform);
          final scaffold = tester.widget<Scaffold>(find.byType(Scaffold));
          expect(scaffold.backgroundColor, colorsOf(brightness).bgGround);
        });

        testWidgets('the stage and the action follow the platform frame', (
          tester,
        ) async {
          await _pump(tester, brightness: brightness, platform: platform);
          final ios = platform == TargetPlatform.iOS;
          final stage = tester.getSize(find.byType(YourBodyStage));
          expect(stage, ios ? const Size(353, 440) : const Size(372, 520));
          final figure = tester.getSize(find.byType(AppPhotoSlot));
          expect(figure, ios ? const Size(200, 327) : const Size(220, 359));
          final action = tester.getSize(
            find
                .ancestor(
                  of: find.text('Try Looks on Your Body'),
                  matching: find.byType(Container),
                )
                .first,
          );
          expect(action.height, AppLayoutTokens.controlHeight);
        });

        testWidgets('Side swaps the thumbs to Front and Back', (tester) async {
          await _pump(tester, brightness: brightness, platform: platform);
          List<String> thumbs() => tester
              .widgetList<AppAngleThumb>(find.byType(AppAngleThumb))
              .map((thumb) => thumb.label)
              .toList();
          expect(thumbs(), <String>['Side', 'Back']);
          // The switch's Side segment (the thumb label is a second 'Side').
          await tester.tap(find.text('Side').last);
          await tester.pump();
          expect(thumbs(), <String>['Front', 'Back']);
          final control = tester.widget<AppSegmentedControl<BodyViewAngle>>(
            find.byType(AppSegmentedControl<BodyViewAngle>),
          );
          expect(control.selected, BodyViewAngle.side);
        });

        testWidgets('a thumb selects its angle', (tester) async {
          await _pump(tester, brightness: brightness, platform: platform);
          await tester.tap(find.byType(AppAngleThumb).last);
          await tester.pump();
          final control = tester.widget<AppSegmentedControl<BodyViewAngle>>(
            find.byType(AppSegmentedControl<BodyViewAngle>),
          );
          expect(control.selected, BodyViewAngle.back);
        });

        testWidgets('Retake, Try Looks and Back call out', (tester) async {
          final calls = <String>[];
          await _pump(
            tester,
            brightness: brightness,
            platform: platform,
            onBack: () => calls.add('back'),
            onRetake: () => calls.add('retake'),
            onTryLooks: () => calls.add('try'),
          );
          await tester.tap(find.text('Retake'));
          await tester.tap(find.text('Try Looks on Your Body'));
          await tester.tap(find.bySemanticsLabel('Back').first);
          expect(calls, <String>['retake', 'try', 'back']);
        });

        testWidgets('loading mirrors the loaded layout', (tester) async {
          final pending = _PendingBody();
          await _pump(
            tester,
            brightness: brightness,
            platform: platform,
            repo: pending,
          );
          expect(find.byType(FitBone), findsWidgets);
          expect(find.text('Your 3D Body'), findsOneWidget);
          expect(find.text('Retake'), findsNothing);
          // The eyebrow claims a built body: never over the bones.
          expect(find.text('Built from Your 2 Photos'), findsNothing);
          expect(find.byType(YourBodyStage), findsNothing);
          pending.completer.complete(BodyRepositoryFake.figmaBody);
          await tester.pump();
          await tester.pump();
          expect(find.byType(YourBodyStage), findsOneWidget);
          expect(find.byType(FitBone), findsNothing);
        });

        testWidgets('the empty state never says the body was built', (
          tester,
        ) async {
          await _pump(
            tester,
            brightness: brightness,
            platform: platform,
            repo: const BodyRepositoryFake(body: null),
          );
          expect(find.text('No 3D body yet'), findsOneWidget);
          expect(find.text('Built from Your 2 Photos'), findsNothing);
        });

        testWidgets('no scan yet shows the empty state', (tester) async {
          final calls = <String>[];
          await _pump(
            tester,
            brightness: brightness,
            platform: platform,
            repo: const BodyRepositoryFake(body: null),
            onRetake: () => calls.add('retake'),
          );
          expect(find.text('No 3D body yet'), findsOneWidget);
          expect(
            find.text('Take your measurements to build one.'),
            findsOneWidget,
          );
          expect(find.byType(YourBodyStage), findsNothing);
          await tester.tap(find.text('Take Measurements'));
          expect(calls, <String>['retake']);
        });

        testWidgets('a failed load shows Try Again, which reloads', (
          tester,
        ) async {
          final repo = _ThrowingBody();
          await _pump(
            tester,
            brightness: brightness,
            platform: platform,
            repo: repo,
          );
          expect(
            find.text('Your 3D body could not be loaded.'),
            findsOneWidget,
          );
          expect(repo.calls, 1);
          await tester.tap(find.text('Try Again'));
          await tester.pump();
          await tester.pump();
          expect(repo.calls, 2);
        });
      });
    }
  }

  group('YourBodyScreen on a small phone', () {
    testWidgets('scrolls and scales without overflowing', (tester) async {
      await _pump(
        tester,
        brightness: Brightness.light,
        platform: TargetPlatform.android,
      );
      tester.view.physicalSize = const Size(320, 568);
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(find.byType(YourBodyStage), findsOneWidget);
      expect(find.text('Try Looks on Your Body'), findsOneWidget);
    });
  });

  group('YourBodyScreen height unit (C68)', () {
    testWidgets('reads the height in feet and inches where the region quotes '
        'them', (tester) async {
      await _pump(
        tester,
        brightness: Brightness.light,
        platform: TargetPlatform.iOS,
        region: 'NG',
      );
      expect(find.text('5 ft 8 in'), findsOneWidget);
      expect(find.text('172.7 cm'), findsNothing);
    });

    testWidgets('reads the height in centimetres in a metric region', (
      tester,
    ) async {
      await _pump(
        tester,
        brightness: Brightness.dark,
        platform: TargetPlatform.android,
        region: 'FR',
      );
      expect(find.text('172.7 cm'), findsOneWidget);
      expect(find.text('5 ft 8 in'), findsNothing);
    });

    testWidgets('follows the pick made in Settings', (tester) async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      await _pump(
        tester,
        brightness: Brightness.light,
        platform: TargetPlatform.iOS,
      );
      expect(find.text('5 ft 8 in'), findsOneWidget);
      final container = ProviderScope.containerOf(
        tester.element(find.byType(YourBodyScreen)),
      );
      await container
          .read(heightUnitControllerProvider.notifier)
          .set(HeightUnit.cm);
      await tester.pump();
      expect(find.text('172.7 cm'), findsOneWidget);
    });
  });

  group('YourBodyScreen live viewer', () {
    const live = BodyProfile(
      heightCm: 172.7,
      torsoCm: 92.71,
      waistCm: 73.66,
      hipCm: 104.14,
      shoulderCm: 38.1,
      trouserLengthCm: 101.6,
      modelUrl: 'https://example.test/body.glb',
    );

    testWidgets('a model draws the live viewer and a thumb re-aims it', (
      tester,
    ) async {
      final specs = <BodyViewerSurfaceSpec>[];
      await _pump(
        tester,
        brightness: Brightness.light,
        platform: TargetPlatform.iOS,
        repo: const BodyRepositoryFake(body: live),
        surfaceBuilder: (context, spec) {
          specs.add(spec);
          return const SizedBox.expand(key: Key('live-surface'));
        },
      );
      expect(find.byKey(const Key('live-surface')), findsOneWidget);
      expect(find.byType(BodyFigureSkeleton), findsOneWidget);
      expect(specs.last.modelSource, 'https://example.test/body.glb');
      expect(specs.last.angle, BodyViewAngle.front);
      specs.last.onLoaded();
      await tester.pump();
      expect(find.byType(BodyFigureSkeleton), findsNothing);
      await tester.tap(find.text('Back').last);
      await tester.pump();
      expect(specs.last.angle, BodyViewAngle.back);
    });

    testWidgets('Reset View appears once loaded and frames the front again', (
      tester,
    ) async {
      final specs = <BodyViewerSurfaceSpec>[];
      await _pump(
        tester,
        brightness: Brightness.light,
        platform: TargetPlatform.iOS,
        repo: const BodyRepositoryFake(body: live),
        surfaceBuilder: (context, spec) {
          specs.add(spec);
          return const SizedBox.expand(key: Key('live-surface'));
        },
      );
      expect(find.text('Reset View'), findsNothing);
      specs.last.onLoaded();
      await tester.pump();
      await tester.tap(find.text('Back').last);
      await tester.pump();
      await tester.tap(find.text('Reset View'));
      await tester.pump();
      expect(specs.last.angle, BodyViewAngle.front);
      expect(specs.last.resetCount, 1);
    });

    testWidgets('a failed viewer falls back to the render with a Retry', (
      tester,
    ) async {
      final specs = <BodyViewerSurfaceSpec>[];
      await _pump(
        tester,
        brightness: Brightness.light,
        platform: TargetPlatform.iOS,
        repo: const BodyRepositoryFake(body: live),
        surfaceBuilder: (context, spec) {
          specs.add(spec);
          return const SizedBox.expand(key: Key('live-surface'));
        },
      );
      specs.last.onFailed();
      await tester.pump();
      expect(find.byKey(const Key('live-surface')), findsNothing);
      expect(find.byType(AppPhotoSlot), findsOneWidget);
      expect(
        find.text('The 3D body could not be shown on this device.'),
        findsOneWidget,
      );
      await tester.tap(find.text('Retry'));
      await tester.pump();
      expect(find.byKey(const Key('live-surface')), findsOneWidget);
      expect(
        find.text('The 3D body could not be shown on this device.'),
        findsNothing,
      );
    });
  });

  group('YourBodyScreen men template', () {
    testWidgets('names the chest, not the bust', (tester) async {
      await _pump(
        tester,
        brightness: Brightness.light,
        platform: TargetPlatform.iOS,
        repo: const BodyRepositoryFake(
          body: BodyProfile(
            heightCm: 180,
            torsoCm: 101.6,
            torsoRegion: BodyRegion.chest,
            waistCm: 86.4,
            hipCm: 100,
            shoulderCm: 47,
            trouserLengthCm: 104,
          ),
        ),
      );
      expect(find.text('Chest'), findsOneWidget);
      expect(find.text('Bust'), findsNothing);
      expect(find.text('Within 0.6 in'), findsNothing);
      final stats = tester.widgetList<AppStat>(find.byType(AppStat)).length;
      expect(stats, 6);
    });
  });
}
