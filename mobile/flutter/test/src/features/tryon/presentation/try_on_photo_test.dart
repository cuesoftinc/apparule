import 'dart:async';

import 'package:apparule/src/core/data/api_errors.dart';
import 'package:apparule/src/core/ui/skeleton_image.dart';
import 'package:apparule/src/features/body/data/body_repository.dart';
import 'package:apparule/src/features/body/data/body_repository_fake.dart';
import 'package:apparule/src/features/tryon/data/try_on_repository.dart';
import 'package:apparule/src/features/tryon/data/try_on_repository_fake.dart';
import 'package:apparule/src/features/tryon/domain/try_on_render.dart';
import 'package:apparule/src/features/tryon/presentation/try_on_body_stage.dart';
import 'package:apparule/src/features/tryon/presentation/try_on_photo.dart';
import 'package:apparule/src/features/tryon/presentation/try_on_screen.dart';
import 'package:apparule/src/features/tryon/presentation/try_on_view_model.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart' show Override;

import '../../../../helpers/pump_fit_screen.dart';

const TryOnPolling _fast = TryOnPolling(
  every: Duration(milliseconds: 10),
  timeout: Duration(milliseconds: 50),
  renderTimeout: Duration(milliseconds: 100),
  renderDebounce: Duration(milliseconds: 30),
);

const TryOnRender _making = TryOnRender.rendering();
const TryOnRender _other = TryOnRender.ready(
  imageUrl: '/demo/try-on-render.jpg',
  personKind: TryOnPersonKind.photo,
);

/// A render that waits for the test to answer.
class _SlowRender extends TryOnRepositoryFake {
  final Completer<TryOnRender> answer = Completer<TryOnRender>();

  @override
  Future<TryOnRender> render(
    String postId, {
    String? fabricId,
    String? colourId,
  }) {
    rendered.add((postId: postId, fabricId: fabricId, colourId: colourId));
    return answer.future;
  }
}

final List<TryOnStageSurfaceSpec> _drawn = <TryOnStageSurfaceSpec>[];

Widget _surface(BuildContext context, TryOnStageSurfaceSpec spec) {
  _drawn.add(spec);
  return const SizedBox.expand();
}

Future<void> _settle(WidgetTester tester, {int frames = 8}) async {
  for (var i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 20));
  }
}

/// A sheet slides in over a quarter of a second.
Future<void> _sheet(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _pump(
  WidgetTester tester,
  TryOnRepositoryFake repo, {
  TargetPlatform platform = TargetPlatform.iOS,
  Brightness brightness = Brightness.light,
  BodyRepository body = const BodyRepositoryFake(),
  VoidCallback? onTakeMeasurements,
  void Function(String?, String?)? onOrder,
  Size? size,
  bool settle = true,
}) async {
  _drawn.clear();
  await pumpFitScreen(
    tester,
    TryOnScreen(
      postId: 'p1',
      onBack: () {},
      onOrder: onOrder ?? (_, _) {},
      onTakeMeasurements: onTakeMeasurements ?? () {},
      surfaceBuilder: _surface,
    ),
    brightness: brightness,
    platform: platform,
    size: size ?? Size(platform == TargetPlatform.iOS ? 393 : 412, 1300),
    overrides: <Override>[
      tryOnRepositoryProvider.overrideWithValue(repo),
      bodyRepositoryProvider.overrideWithValue(body),
      tryOnPollingProvider.overrideWithValue(_fast),
    ],
  );
  if (settle) await _settle(tester);
}

void main() {
  for (final platform in <TargetPlatform>[
    TargetPlatform.iOS,
    TargetPlatform.android,
  ]) {
    for (final brightness in Brightness.values) {
      testWidgets(
        'Photo is first: the picture, its note and Order This '
        '(${platform.name} ${brightness.name})',
        (tester) async {
          final orders = <(String?, String?)>[];
          await _pump(
            tester,
            TryOnRepositoryFake(),
            platform: platform,
            brightness: brightness,
            onOrder: (f, c) => orders.add((f, c)),
          );
          expect(tester.takeException(), isNull);
          expect(find.text('Photo'), findsOneWidget);
          expect(find.text('3D'), findsOneWidget);
          expect(find.byType(TryOnPhotoStage), findsOneWidget);
          expect(find.byType(SkeletonImage), findsOneWidget);
          expect(find.byType(TryOnBodyStage), findsNothing);
          expect(find.text('Rendering…'), findsNothing);
          expect(
            find.text(
              'Realistic preview. The picture is generated, so judge the fit '
              'in 3D.',
            ),
            findsOneWidget,
          );
          expect(find.text('Delete This Picture'), findsOneWidget);
          for (final text in <String>[
            'Try On · Lagos',
            'Ade Couture',
            'Ankara Mermaid Dress',
            'Size 12 · Custom Hips',
            'Fabric',
            'Colour',
            '₦148,000',
          ]) {
            expect(find.text(text), findsOneWidget, reason: text);
          }
          await tester.ensureVisible(find.text('Order This'));
          await tester.pump();
          await tester.tap(find.text('Order This'));
          expect(orders, <(String?, String?)>[(null, null)]);
        },
      );
    }
  }

  testWidgets('3D is one tap away, with the fit, and Photo comes back', (
    tester,
  ) async {
    await _pump(tester, TryOnRepositoryFake());
    await tester.tap(find.text('3D'));
    await _settle(tester);
    expect(find.byType(TryOnBodyStage), findsOneWidget);
    expect(_drawn.last.glbUrl, 'https://example.test/fitted.glb');
    expect(find.byType(TryOnPhotoStage), findsNothing);
    expect(find.text('Fits You'), findsWidgets);
    await tester.tap(find.text('Photo'));
    await _settle(tester);
    expect(find.byType(TryOnPhotoStage), findsOneWidget);
    expect(find.byType(TryOnBodyStage), findsNothing);
  });

  testWidgets('Try Again after a failed 3D fit retries and stays on 3D', (
    tester,
  ) async {
    final repo = TryOnRepositoryFake();
    for (var i = 0; i < 20; i++) {
      repo.fits.add(const TryOnFit.processing());
    }
    await _pump(tester, repo, settle: false);
    await _settle(tester, frames: 1);
    await tester.tap(find.text('3D'));
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 20));
    }
    expect(find.text('Fitting is taking longer than usual.'), findsOneWidget);
    repo.fits.clear();
    await tester.tap(find.text('Try Again'));
    await _settle(tester);
    expect(find.byType(TryOnBodyStage), findsOneWidget);
    expect(find.byType(TryOnPhotoStage), findsNothing);
  });

  testWidgets('fabric and colour retint the 3D view live, with no request', (
    tester,
  ) async {
    final repo = TryOnRepositoryFake();
    await _pump(tester, repo);
    await tester.tap(find.text('3D'));
    await _settle(tester);
    await tester.tap(find.text('Lace'));
    await tester.pump();
    expect(_drawn.last.appearance.fabric, isNotNull);
    await _settle(tester);
    expect(repo.rendered.length, 1);
  });

  testWidgets("the frame is the render's 2:3, at most 360 wide", (
    tester,
  ) async {
    await _pump(tester, TryOnRepositoryFake());
    final frame = tester.getRect(find.byType(TryOnPhotoFrame));
    expect(frame.width / frame.height, closeTo(2 / 3, 0.001));
    expect(frame.width, lessThanOrEqualTo(360));
  });

  group("the Rendering… skeleton is the picture's rectangle", () {
    testWidgets('a new fabric dims the old picture under the skeleton', (
      tester,
    ) async {
      final repo = TryOnRepositoryFake();
      await _pump(tester, repo);
      final ready = tester.getRect(find.byType(TryOnPhotoFrame));
      repo.renders.addAll(<Object>[_making, _making, _other]);
      await tester.tap(find.text('Aso Oke'));
      await tester.pump();
      // The choice rests 30 ms first; the picture has not been dimmed yet.
      expect(find.text('Rendering…'), findsNothing);
      await tester.pump(const Duration(milliseconds: 35));
      await tester.pump();
      expect(find.text('Rendering…'), findsOneWidget);
      expect(find.byType(SkeletonImage), findsOneWidget, reason: 'old picture');
      expect(tester.getRect(find.byType(TryOnPhotoFrame)), ready);
      await _settle(tester);
      expect(find.text('Rendering…'), findsNothing);
      expect(repo.rendered.last.fabricId, 'aso-oke');
      expect(tester.getRect(find.byType(TryOnPhotoFrame)), ready);
    });

    testWidgets('the previous picture shows at once, before the request', (
      tester,
    ) async {
      final repo = _SlowRender()
        ..previousRender = const TryOnRender.ready(
          imageUrl: '/demo/try-on-render.jpg',
        );
      await _pump(tester, repo);
      expect(find.byType(SkeletonImage), findsOneWidget);
      expect(find.text('Rendering…'), findsNothing);
      repo.answer.complete(_other);
      await _settle(tester);
      expect(find.byType(SkeletonImage), findsOneWidget);
    });
  });

  testWidgets(
    'a picture that does not load shows Try Again, not a blank card',
    (tester) async {
      final repo = TryOnRepositoryFake()
        ..renders.add(
          const TryOnRender.ready(imageUrl: 'https://cdn.example/gone.jpg'),
        );
      await _pump(tester, repo);
      expect(find.text('Your picture could not be shown.'), findsOneWidget);
      expect(find.text('Try Again'), findsOneWidget);
      await tester.tap(find.text('Try Again'));
      await _settle(tester);
      expect(find.text('Your picture could not be shown.'), findsNothing);
      expect(find.byType(SkeletonImage), findsOneWidget);
      expect(repo.rendered.length, 2);
    },
  );

  group('consent', () {
    testWidgets('behind the sheet nothing says a picture is being made '
        '(N221)', (tester) async {
      final repo = TryOnRepositoryFake()..photoConsentRequired = true;
      await _pump(tester, repo);
      await _sheet(tester);
      expect(find.text('Use Your Photo'), findsOneWidget);
      expect(find.text('Rendering…'), findsNothing);
      expect(
        find.text('Making your picture, up to five minutes'),
        findsNothing,
      );
    });

    testWidgets('the stage waiting for consent asks from its own button', (
      tester,
    ) async {
      for (final phase in <TryOnPhotoPhase>[
        TryOnPhotoPhase.consentNeeded,
        TryOnPhotoPhase.declined,
      ]) {
        var asked = 0;
        await pumpFitScreen(
          tester,
          Scaffold(
            body: TryOnPhotoStage(
              phase: phase,
              imageUrl: null,
              semanticLabel: 'You',
              onTryAgain: () {},
              onAllowPhoto: () => asked++,
            ),
          ),
          brightness: Brightness.light,
          platform: TargetPlatform.iOS,
        );
        expect(find.text('Rendering…'), findsNothing, reason: phase.name);
        await tester.tap(find.text('Use My Photo'));
        expect(asked, 1, reason: phase.name);
      }
    });

    testWidgets('the one-time sheet, Allow makes the picture', (tester) async {
      final repo = TryOnRepositoryFake()..photoConsentRequired = true;
      await _pump(tester, repo);
      await _sheet(tester);
      expect(find.text('Use Your Photo'), findsOneWidget);
      expect(
        find.text(
          'Your photo is sent to our try-on provider to make this picture. '
          'Only you can see it, and you can delete it any time.',
        ),
        findsOneWidget,
      );
      expect(find.text('Not Now'), findsOneWidget);
      await tester.tap(find.text('Allow'));
      await _sheet(tester);
      expect(repo.consentAnswers, <bool>[true]);
      expect(find.text('Use Your Photo'), findsNothing);
      expect(find.byType(SkeletonImage), findsOneWidget);
      expect(repo.rendered.length, 2);
    });

    testWidgets('Not Now uses the body picture', (tester) async {
      final repo = TryOnRepositoryFake()..photoConsentRequired = true;
      await _pump(tester, repo);
      await _sheet(tester);
      await tester.tap(find.text('Not Now'));
      await _sheet(tester);
      expect(repo.consentAnswers, <bool>[false]);
      expect(find.byType(SkeletonImage), findsOneWidget);
      expect(find.byType(TryOnPhotoStage), findsOneWidget);
    });

    testWidgets('Not Now with no body picture to give is the 3D view', (
      tester,
    ) async {
      final repo = TryOnRepositoryFake()
        ..renders.addAll(<Object>[
          const ConsentRequiredError(),
          const ConsentRequiredError(),
        ]);
      await _pump(tester, repo);
      await _sheet(tester);
      await tester.tap(find.text('Not Now'));
      await _sheet(tester);
      expect(find.text('Photo'), findsNothing);
      expect(find.byType(TryOnBodyStage), findsOneWidget);
    });
  });

  group('the note under the picture (N221)', () {
    for (final scale in <double>[1, 1.3, 2]) {
      testWidgets('shows whole on an iPhone at text size $scale', (
        tester,
      ) async {
        tester.view.padding = const FakeViewPadding(top: 62, bottom: 34);
        addTearDown(tester.view.resetPadding);
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.platformDispatcher.clearAllTestValues);
        await _pump(tester, TryOnRepositoryFake(), size: const Size(402, 874));
        expect(tester.takeException(), isNull);
        final note = tester.getRect(find.textContaining('judge the fit'));
        // The scroll view ends at the home indicator's inset.
        expect(note.bottom, lessThanOrEqualTo(874 - 34));
        final picture = tester.getRect(
          find.descendant(
            of: find.byType(TryOnPhotoStage),
            matching: find.byType(AspectRatio),
          ),
        );
        expect(picture.width / picture.height, closeTo(2 / 3, 0.01));
      });
    }
  });

  group('states', () {
    testWidgets('rate limited says so plainly, and Try Again asks again', (
      tester,
    ) async {
      final repo = TryOnRepositoryFake()
        ..renders.add(RateLimitedError('slow down'));
      await _pump(tester, repo);
      expect(find.text('Try again in a few minutes'), findsOneWidget);
      expect(find.text('Try Again'), findsOneWidget);
      // No dead end: the 3D view and Order This stay open.
      expect(find.text('Order This'), findsOneWidget);
      await tester.tap(find.text('Try Again'));
      await _settle(tester);
      expect(find.text('Try again in a few minutes'), findsNothing);
      expect(find.byType(SkeletonImage), findsOneWidget);
    });

    testWidgets(
      'the 24-hour limit says why and when it lifts, with no Try Again',
      (
        tester,
      ) async {
        final repo = TryOnRepositoryFake()
          ..renders.add(
            RateLimitedError(
              'slow down',
              retryAfter: const Duration(hours: 5),
              details: <String, Object?>{
                'reason': 'render_day_limit',
                'limit': 20,
                'reset_at': DateTime.now()
                    .add(const Duration(hours: 5))
                    .toUtc()
                    .toIso8601String(),
              },
            ),
          );
        await _pump(tester, repo);
        expect(find.text('Daily Limit Reached'), findsOneWidget);
        expect(
          find.textContaining('You’ve used all 20 of today’s Try On pictures.'),
          findsOneWidget,
        );
        expect(find.text('Try again in a few minutes'), findsNothing);
        expect(find.text('Try Again'), findsNothing);
        expect(find.text('Order This'), findsOneWidget);
      },
    );

    testWidgets('an hourly limit names its time and keeps Try Again', (
      tester,
    ) async {
      final repo = TryOnRepositoryFake()
        ..renders.add(
          RateLimitedError(
            'slow down',
            details: <String, Object?>{
              'reason': 'render_post_hour_limit',
              'limit': 3,
              'reset_at': DateTime.now()
                  .add(const Duration(minutes: 40))
                  .toUtc()
                  .toIso8601String(),
            },
          ),
        );
      await _pump(tester, repo);
      expect(
        find.textContaining('You’ve asked for a lot of pictures.'),
        findsOneWidget,
      );
      expect(find.text('Try Again'), findsOneWidget);
    });

    testWidgets('a failure says so and Try Again asks again', (tester) async {
      final repo = TryOnRepositoryFake()..renders.add(StateError('offline'));
      await _pump(tester, repo);
      expect(find.text('Your picture could not be shown.'), findsOneWidget);
      await tester.tap(find.text('Try Again'));
      await _settle(tester);
      expect(find.text('Your picture could not be shown.'), findsNothing);
      expect(find.byType(SkeletonImage), findsOneWidget);
    });

    testWidgets('capability off: the 3D view alone, no control', (
      tester,
    ) async {
      await _pump(tester, TryOnRepositoryFake()..renderUnavailable = true);
      expect(find.text('Photo'), findsNothing);
      expect(find.text('3D'), findsNothing);
      expect(find.byType(TryOnBodyStage), findsOneWidget);
      expect(find.text('Fits You'), findsWidgets);
    });

    testWidgets('no_person choose_look names the body look to choose', (
      tester,
    ) async {
      await _pump(
        tester,
        TryOnRepositoryFake()
          ..noPerson = true
          ..noPersonNext = NoPersonError.chooseLook,
      );
      expect(find.text('Pick Your Skin Tone'), findsOneWidget);
      expect(find.text('Pick Skin Tone'), findsOneWidget);
      expect(find.text('Take Measurements'), findsNothing);
    });

    testWidgets('no_person with no body hands off to Measure', (tester) async {
      final calls = <String>[];
      await _pump(
        tester,
        TryOnRepositoryFake()..noPerson = true,
        body: const BodyRepositoryFake(body: null),
        onTakeMeasurements: () => calls.add('measure'),
      );
      expect(
        find.text('Add your photo or measurements to see this look on you.'),
        findsOneWidget,
      );
      await tester.tap(find.text('Take Measurements').first);
      expect(calls, <String>['measure']);
    });

    testWidgets('with a photo but no 3D body, 3D asks for measurements', (
      tester,
    ) async {
      final calls = <String>[];
      await _pump(
        tester,
        TryOnRepositoryFake(),
        body: const BodyRepositoryFake(body: null),
        onTakeMeasurements: () => calls.add('measure'),
      );
      expect(find.byType(TryOnPhotoStage), findsOneWidget);
      expect(find.text('No 3D body yet'), findsNothing);
      await tester.tap(find.text('3D'));
      await _settle(tester);
      expect(find.text('No 3D body yet'), findsOneWidget);
      await tester.tap(find.text('Take Measurements'));
      expect(calls, <String>['measure']);
    });
  });

  group('Delete This Picture', () {
    testWidgets('asks first; Cancel keeps it', (tester) async {
      final repo = TryOnRepositoryFake();
      await _pump(tester, repo);
      await tester.tap(find.text('Delete This Picture'));
      await _sheet(tester);
      expect(find.text('Delete'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await _sheet(tester);
      expect(repo.deleted, isEmpty);
      expect(find.byType(SkeletonImage), findsOneWidget);
    });

    testWidgets('Delete removes it and lands on 3D', (tester) async {
      final repo = TryOnRepositoryFake();
      await _pump(tester, repo);
      await tester.tap(find.text('Delete This Picture'));
      await _sheet(tester);
      await tester.tap(find.text('Delete'));
      await _sheet(tester);
      expect(repo.deleted, <String>['p1']);
      expect(find.text('Picture deleted'), findsOneWidget);
      expect(find.byType(TryOnBodyStage), findsOneWidget);
      expect(find.byType(TryOnPhotoStage), findsNothing);
    });
  });

  testWidgets('a picture has no share action', (tester) async {
    await _pump(tester, TryOnRepositoryFake());
    expect(find.textContaining('Share'), findsNothing);
    expect(find.byTooltip('Share'), findsNothing);
  });
}
