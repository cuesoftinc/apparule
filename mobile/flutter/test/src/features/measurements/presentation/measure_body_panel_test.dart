import 'dart:async';

import 'package:apparule/src/core/data/api_errors.dart';
import 'package:apparule/src/core/ui/banner.dart';
import 'package:apparule/src/core/ui/body_viewer.dart';
import 'package:apparule/src/core/ui/skeleton_image.dart';
import 'package:apparule/src/features/auth/data/auth_repository_fake.dart';
import 'package:apparule/src/features/body/data/portrait_repository_fake.dart';
import 'package:apparule/src/features/body/presentation/body_3d.dart';
import 'package:apparule/src/features/measurements/presentation/measure_rings.dart';
import 'package:apparule/src/features/measurements/presentation/measure_tab_screen.dart';
import 'package:apparule/src/features/tryon/data/try_on_repository.dart'
    show ConsentRequiredError;
import 'package:apparule/src/features/tryon/domain/try_on_render.dart';
import 'package:apparule/src/features/tryon/presentation/try_on_body_stage.dart'
    show TryOnStageCard;
import 'package:apparule/src/features/tryon/presentation/try_on_photo.dart';
import 'package:apparule/src/features/tryon/presentation/try_on_view_model.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart' show Override;

import '../../../../helpers/boot_app.dart';
import '../../../../helpers/icon_action.dart';

const TryOnPolling _fast = TryOnPolling(
  every: Duration(milliseconds: 10),
  renderTimeout: Duration(milliseconds: 100),
);

/// A portrait request that waits for the test to answer.
class _SlowPortrait extends PortraitRepositoryFake {
  final Completer<TryOnRender> answer = Completer<TryOnRender>();

  @override
  Future<TryOnRender> render() {
    rendered++;
    return answer.future;
  }
}

Future<void> _settle(WidgetTester tester, {int frames = 8}) async {
  for (var i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 20));
  }
}

Future<void> _sheet(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _boot(
  WidgetTester tester,
  PortraitRepositoryFake portrait, {
  bool settle = true,
  Size size = const Size(393, 852),
  BodyViewerSurfaceBuilder? surface,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await pumpBootedApp(
    tester,
    reducedMotion: true,
    settle: false,
    authRepository: AuthRepositoryFake(
      initialSession: AuthRepositoryFake.seedSession,
    ),
    portraitRepository: portrait,
    overrides: <Override>[
      measureBodySurfaceProvider.overrideWithValue(
        surface ??
            (context, spec) => const SizedBox.expand(key: Key('surface')),
      ),
      tryOnPollingProvider.overrideWithValue(_fast),
    ],
  );
  routerOf(tester).go('/measure');
  await tester.pump();
  if (settle) await _settle(tester, frames: 12);
}

void main() {
  test('a PNG picture is the server cut-out, a JPEG the older opaque one', () {
    expect(isCutOutPicture('https://x.test/a/b/c.png?sig=1'), isTrue);
    expect(isCutOutPicture('https://x.test/a/b/c.jpg?x=.png'), isFalse);
  });

  testWidgets('Photo is first: the portrait on the page, no card, no share '
      'of the picture', (tester) async {
    await _boot(tester, PortraitRepositoryFake());
    expect(tester.takeException(), isNull);
    expect(find.text('Photo'), findsOneWidget);
    expect(find.text('3D'), findsOneWidget);
    expect(find.byType(TryOnPhotoStage), findsOneWidget);
    expect(find.byType(SkeletonImage), findsOneWidget);
    // The person stands on the page: no card or backdrop box around them.
    expect(find.byType(TryOnStageCard), findsNothing);
    expect(find.byType(Body3D), findsNothing);
    expect(find.text('Delete This Picture'), findsNothing);
  });

  testWidgets('3D is one tap away, the portrait comes back', (tester) async {
    await _boot(tester, PortraitRepositoryFake());
    await tester.tap(find.text('3D'));
    await _settle(tester);
    expect(find.byType(Body3D), findsOneWidget);
    expect(find.byKey(const Key('surface')), findsOneWidget);
    expect(find.byType(TryOnPhotoStage), findsNothing);
    await tester.tap(find.text('Photo'));
    await _settle(tester);
    expect(find.byType(TryOnPhotoStage), findsOneWidget);
    expect(find.byType(Body3D), findsNothing);
  });

  group('the rings stand only over a drawn body', () {
    BodyViewerSurfaceBuilder reports({required bool loads}) =>
        (context, spec) => _Reporting(spec: spec, loads: loads);

    testWidgets('a loaded 3D body carries the rings', (tester) async {
      await _boot(
        tester,
        PortraitRepositoryFake(),
        surface: reports(loads: true),
      );
      await tester.tap(find.text('3D'));
      await _settle(tester);
      expect(find.byType(MeasureRings), findsOneWidget);
    });

    testWidgets('a 3D body that could not be shown has no rings over its '
        'error', (tester) async {
      await _boot(
        tester,
        PortraitRepositoryFake(),
        surface: reports(loads: false),
      );
      await tester.tap(find.text('3D'));
      await _settle(tester);
      expect(
        find.text('The 3D body could not be shown on this device.'),
        findsOneWidget,
      );
      expect(find.byType(AppBanner), findsOneWidget);
      expect(find.byType(MeasureRings), findsNothing);
    });

    testWidgets('a 3D body still loading has no rings over its skeleton', (
      tester,
    ) async {
      await _boot(tester, PortraitRepositoryFake());
      await tester.tap(find.text('3D'));
      await _settle(tester);
      expect(find.byKey(const Key('surface')), findsOneWidget);
      expect(find.byType(MeasureRings), findsNothing);
    });
  });

  group('consent', () {
    testWidgets('the one-time sheet also says the portrait; Allow makes it', (
      tester,
    ) async {
      final repo = PortraitRepositoryFake()..photoConsentRequired = true;
      await _boot(tester, repo);
      await _sheet(tester);
      expect(find.text('Use Your Photo'), findsOneWidget);
      expect(
        find.text(
          'Your photo is sent to our try-on provider to make this portrait and '
          'your Try On pictures. Only you can see them, and you can delete '
          'them any time.',
        ),
        findsOneWidget,
      );
      await tester.tap(find.text('Allow'));
      await _sheet(tester);
      expect(repo.consentAnswers, <bool>[true]);
      expect(find.byType(SkeletonImage), findsOneWidget);
    });

    testWidgets('Not Now lands on the 3D body; Photo can still ask (N221)', (
      tester,
    ) async {
      final repo = PortraitRepositoryFake()..photoConsentRequired = true;
      await _boot(tester, repo);
      await _sheet(tester);
      await tester.tap(find.text('Not Now'));
      await _sheet(tester);
      expect(repo.consentAnswers, <bool>[false]);
      expect(find.byType(Body3D), findsOneWidget);
      expect(find.text('Use Your Photo'), findsNothing);
      // The Photo tab is the explicit way back: it offers, never renders.
      await tester.tap(find.text('Photo'));
      await _sheet(tester);
      expect(find.byType(SkeletonImage), findsNothing);
      await tester.tap(find.text('Use My Photo'));
      await _sheet(tester);
      expect(find.text('Use Your Photo'), findsOneWidget);
    });

    testWidgets('consent_required with no stored yes opens the sheet', (
      tester,
    ) async {
      final repo = PortraitRepositoryFake()
        ..renders.add(const ConsentRequiredError());
      await _boot(tester, repo);
      await _sheet(tester);
      expect(find.text('Use Your Photo'), findsOneWidget);
    });
  });

  group('without a portrait the panel is the 3D body alone', () {
    testWidgets('no_person: no front capture photo', (tester) async {
      await _boot(tester, PortraitRepositoryFake()..noPerson = true);
      expect(find.text('Photo'), findsNothing);
      expect(find.text('3D'), findsNothing);
      expect(find.byType(Body3D), findsOneWidget);
    });

    testWidgets('capability off', (tester) async {
      await _boot(tester, PortraitRepositoryFake()..renderUnavailable = true);
      expect(find.text('Photo'), findsNothing);
      expect(find.byType(Body3D), findsOneWidget);
    });
  });

  group('states', () {
    testWidgets('rate limited says so, Try Again asks again', (tester) async {
      final repo = PortraitRepositoryFake()
        ..renders.add(RateLimitedError('slow down'));
      await _boot(tester, repo);
      expect(find.text('Try again in a few minutes'), findsOneWidget);
      await tester.tap(find.text('Try Again'));
      await _settle(tester);
      expect(find.text('Try again in a few minutes'), findsNothing);
      expect(find.byType(SkeletonImage), findsOneWidget);
    });

    testWidgets('failed says so, Try Again asks again', (tester) async {
      final repo = PortraitRepositoryFake()..renders.add(StateError('offline'));
      await _boot(tester, repo);
      expect(find.text('Your picture could not be shown.'), findsOneWidget);
      await tester.tap(find.text('Try Again'));
      await _settle(tester);
      expect(find.text('Your picture could not be shown.'), findsNothing);
    });

    testWidgets('a picture that does not load shows Try Again, not a blank '
        'card', (tester) async {
      final repo = PortraitRepositoryFake()
        ..renders.add(
          const TryOnRender.ready(imageUrl: 'https://cdn.example/gone.jpg'),
        );
      await _boot(tester, repo);
      expect(find.text('Your picture could not be shown.'), findsOneWidget);
      expect(find.text('Try Again'), findsOneWidget);
      await tester.tap(find.text('Try Again'));
      await _settle(tester);
      expect(find.byType(SkeletonImage), findsOneWidget);
    });

    testWidgets('the latest portrait shows at once, before the request', (
      tester,
    ) async {
      final repo = _SlowPortrait()..previous = PortraitRepositoryFake.sample;
      await _boot(tester, repo);
      expect(find.byType(SkeletonImage), findsOneWidget);
      expect(find.text('Rendering…'), findsNothing);
      repo.answer.complete(PortraitRepositoryFake.sample);
      await _settle(tester);
      expect(find.byType(SkeletonImage), findsOneWidget);
    });
  });

  group('Delete This Picture (in More)', () {
    Future<void> openDelete(WidgetTester tester) async {
      await tester.tap(iconAction('More'));
      await _sheet(tester);
      await tester.tap(find.text('Delete This Picture'));
      await _sheet(tester);
    }

    testWidgets('asks first; Cancel keeps it', (tester) async {
      final repo = PortraitRepositoryFake();
      await _boot(tester, repo);
      await openDelete(tester);
      expect(
        find.text(
          'Your portrait is removed. You can make a new one any '
          'time.',
        ),
        findsOneWidget,
      );
      await tester.tap(find.text('Cancel'));
      await _sheet(tester);
      expect(repo.deleted, 0);
      expect(find.byType(SkeletonImage), findsOneWidget);
    });

    testWidgets('Delete removes it and lands on 3D', (tester) async {
      final repo = PortraitRepositoryFake();
      await _boot(tester, repo);
      await openDelete(tester);
      await tester.tap(find.text('Delete'));
      await _sheet(tester);
      expect(repo.deleted, 1);
      expect(find.text('Picture deleted'), findsOneWidget);
      expect(find.byType(Body3D), findsOneWidget);
      expect(find.byType(TryOnPhotoStage), findsNothing);
    });
  });
}

/// A surface that reports, after its first frame, that the model loaded or
/// failed, as model-viewer does.
class _Reporting extends StatefulWidget {
  const _Reporting({required this.spec, required this.loads});

  final BodyViewerSurfaceSpec spec;
  final bool loads;

  @override
  State<_Reporting> createState() => _ReportingState();
}

class _ReportingState extends State<_Reporting> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      widget.loads ? widget.spec.onLoaded() : widget.spec.onFailed();
    });
  }

  @override
  Widget build(BuildContext context) => const SizedBox.expand();
}
