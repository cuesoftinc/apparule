import 'dart:async';

import 'package:apparule/src/core/data/api_errors.dart';
import 'package:apparule/src/core/theme/tokens/layout_tokens.dart';
import 'package:apparule/src/core/ui/body_viewer.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/segmented_control.dart';
import 'package:apparule/src/core/ui/skeleton_image.dart';
import 'package:apparule/src/features/auth/data/auth_repository_fake.dart';
import 'package:apparule/src/features/body/data/portrait_repository_fake.dart';
import 'package:apparule/src/features/body/presentation/body_3d.dart';
import 'package:apparule/src/features/measurements/presentation/measure_body_panel.dart';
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

const TryOnPolling _fast = TryOnPolling(
  every: Duration(milliseconds: 10),
  renderTimeout: Duration(milliseconds: 100),
);

const TryOnRender _making = TryOnRender.rendering();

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
  Size size = const Size(400, 1900),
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

  testWidgets('Photo is first: the portrait, its note and Delete', (
    tester,
  ) async {
    await _boot(tester, PortraitRepositoryFake());
    expect(tester.takeException(), isNull);
    expect(find.text('Photo'), findsOneWidget);
    expect(find.text('3D'), findsOneWidget);
    expect(find.byType(TryOnPhotoStage), findsOneWidget);
    expect(find.byType(SkeletonImage), findsOneWidget);
    // The person stands on the page: no card or backdrop box around them.
    expect(find.byType(TryOnStageCard), findsNothing);
    expect(find.byType(Body3D), findsNothing);
    expect(
      find.text(
        'Realistic preview. The picture is generated, so judge the fit in 3D.',
      ),
      findsOneWidget,
    );
    expect(find.text('Delete This Picture'), findsOneWidget);
    // The portrait is private: the panel has no share action.
    expect(
      find.descendant(
        of: find.byType(MeasureBodyPanel),
        matching: find.textContaining('Share'),
      ),
      findsNothing,
    );
  });

  testWidgets('the note and Delete sit on the 20 margin, 12 under the '
      'toggle and the card, and Delete is a 44 target', (tester) async {
    await _boot(tester, PortraitRepositoryFake());
    final note = find.text(
      'Realistic preview. The picture is generated, so judge the fit in 3D.',
    );
    expect(
      tester.getTopLeft(note).dx,
      greaterThanOrEqualTo(AppLayoutTokens.pageMargin),
    );
    expect(
      tester.getTopRight(note).dx,
      lessThanOrEqualTo(400 - AppLayoutTokens.pageMargin),
    );
    final stage = tester.getRect(find.byType(TryOnPhotoStage));
    final tabs = tester.getRect(find.text('Photo'));
    expect(stage.top - tabs.bottom, greaterThanOrEqualTo(12));
    expect(tester.getTopLeft(note).dy - stage.bottom, greaterThanOrEqualTo(12));
    final delete = tester.getRect(
      find.ancestor(
        of: find.text('Delete This Picture'),
        matching: find.byType(Button),
      ),
    );
    expect(delete.height, greaterThanOrEqualTo(44));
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

  group('the portrait is drawn in the 3D stage rectangle', () {
    testWidgets('bones, Rendering… and the picture are one box, as high as '
        'the 3D stage', (tester) async {
      final repo = PortraitRepositoryFake()
        ..renders.addAll(<Object>[_making, _making, _making, _making]);
      await _boot(tester, repo, settle: false);
      await tester.pump(const Duration(milliseconds: 5));
      final bones = tester.getRect(find.byType(TryOnPhotoFrame));
      expect(find.text('Rendering…'), findsNothing);
      await tester.pump(const Duration(milliseconds: 15));
      expect(find.text('Rendering…'), findsOneWidget);
      expect(
        find.text('Making your picture, about 20 seconds'),
        findsOneWidget,
      );
      expect(tester.getRect(find.byType(TryOnPhotoFrame)), bones);
      await _settle(tester, frames: 12);
      expect(find.text('Rendering…'), findsNothing);
      final picture = tester.getRect(find.byType(TryOnPhotoFrame));
      expect(picture, bones);
      expect(picture.height, greaterThan(300));

      await tester.tap(find.text('3D'));
      await _settle(tester);
      final stage = tester.getRect(find.byType(BodyViewer3D));
      expect(stage.size, picture.size);
      expect(stage.left, picture.left);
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

    testWidgets('Not Now leaves the 3D body alone', (tester) async {
      final repo = PortraitRepositoryFake()..photoConsentRequired = true;
      await _boot(tester, repo);
      await _sheet(tester);
      await tester.tap(find.text('Not Now'));
      await _sheet(tester);
      expect(repo.consentAnswers, <bool>[false]);
      expect(find.text('Photo'), findsNothing);
      expect(find.byType(Body3D), findsOneWidget);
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

  group('Delete This Picture', () {
    testWidgets('asks first; Cancel keeps it', (tester) async {
      final repo = PortraitRepositoryFake();
      await _boot(tester, repo);
      await tester.tap(find.text('Delete This Picture'));
      await _sheet(tester);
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
      await tester.tap(find.text('Delete This Picture'));
      await _sheet(tester);
      await tester.tap(find.text('Delete'));
      await _sheet(tester);
      expect(repo.deleted, 1);
      expect(find.text('Picture deleted'), findsOneWidget);
      expect(find.byType(Body3D), findsOneWidget);
      expect(find.byType(TryOnPhotoStage), findsNothing);
    });
  });

  testWidgets('on an iPad window the portrait fills the stage box too', (
    tester,
  ) async {
    await _boot(
      tester,
      PortraitRepositoryFake(),
      size: const Size(834, 1194),
    );
    expect(tester.takeException(), isNull);
    final picture = tester.getRect(find.byType(TryOnPhotoFrame));
    expect(picture.height, closeTo(measureBodyHeight(picture.width), 0.01));
  });

  testWidgets('the pulled-up sheet keeps its head and in and cm switch '
      'while the list scrolls, and stops below the Photo and 3D switch', (
    tester,
  ) async {
    await _boot(tester, PortraitRepositoryFake(), size: const Size(400, 1100));
    final scroll = find.descendant(
      of: find.byType(DraggableScrollableSheet),
      matching: find.byType(CustomScrollView),
    );
    await tester.drag(find.text('Your Measurements'), const Offset(0, -1400));
    await tester.pumpAndSettle();

    final tabs = tester.getRect(find.byType(AppSegmentedControl<TryOnTab>));
    expect(tester.getRect(scroll).top, greaterThanOrEqualTo(tabs.bottom));

    final heading = tester.getTopLeft(find.text('Your Measurements'));
    final unit = tester.getTopLeft(find.text('cm').first);
    await tester.drag(scroll, const Offset(0, -300));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.text('Your Measurements')), heading);
    expect(tester.getTopLeft(find.text('cm').first), unit);
    expect(
      tester.widget<CustomScrollView>(scroll).controller!.offset,
      greaterThan(0),
    );
  });
}
