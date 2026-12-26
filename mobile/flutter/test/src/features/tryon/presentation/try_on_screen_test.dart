import 'dart:async';

import 'package:apparule/src/core/ui/fit_readout.dart';
import 'package:apparule/src/core/ui/scroll_inset.dart';
import 'package:apparule/src/core/ui/swatch.dart';
import 'package:apparule/src/features/body/data/body_repository.dart';
import 'package:apparule/src/features/body/data/body_repository_fake.dart';
import 'package:apparule/src/features/body/presentation/body_look_picker.dart';
import 'package:apparule/src/features/body/presentation/fit_screen_frame.dart';
import 'package:apparule/src/features/tryon/data/try_on_repository.dart';
import 'package:apparule/src/features/tryon/data/try_on_repository_fake.dart';
import 'package:apparule/src/features/tryon/domain/garment_3d.dart';
import 'package:apparule/src/features/tryon/domain/try_on_look.dart';
import 'package:apparule/src/features/tryon/presentation/try_on_body_stage.dart';
import 'package:apparule/src/features/tryon/presentation/try_on_photo.dart';
import 'package:apparule/src/features/tryon/presentation/try_on_screen.dart';
import 'package:apparule/src/features/tryon/presentation/try_on_view_model.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart' show Override;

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

/// A look the designer described, with a garment in the given [status]. The
/// picture is off unless photo is set, so these tests read the 3D view
/// alone; the Photo view is in the photo test beside this one.
class _Look extends TryOnRepositoryFake {
  _Look({
    this.status = Garment3dStatus.ready,
    this.designerOptions = false,
    bool photo = false,
  }) {
    renderUnavailable = !photo;
  }

  final Garment3dStatus status;
  final bool designerOptions;

  @override
  Future<TryOnLook> look(String postId) async {
    final base = TryOnRepositoryFake.figmaLook(postId);
    return TryOnLook(
      id: base.id,
      designer: base.designer,
      city: base.city,
      title: base.title,
      fabrics: designerOptions ? base.fabrics : const <TryOnFabric>[],
      colours: designerOptions ? base.colours : const <TryOnColour>[],
      fitPoints: base.fitPoints,
      sizeLabel: base.sizeLabel,
      sizeNote: base.sizeNote,
      leadDays: base.leadDays,
      priceCents: base.priceCents,
      currency: base.currency,
      garment3d: Garment3d(
        status: status,
        kind: Garment3dKind.post,
        glbUrl: status == Garment3dStatus.ready
            ? 'https://example.test/garment.glb'
            : null,
        baseColour: '#8e9ab5',
      ),
    );
  }
}

const TryOnPolling _fast = TryOnPolling(
  every: Duration(milliseconds: 10),
  timeout: Duration(milliseconds: 50),
  renderTimeout: Duration(milliseconds: 50),
  renderDebounce: Duration(milliseconds: 30),
);

List<Override> _with(
  TryOnRepository tryOn, {
  BodyRepository body = const BodyRepositoryFake(),
}) => <Override>[
  tryOnRepositoryProvider.overrideWithValue(tryOn),
  bodyRepositoryProvider.overrideWithValue(body),
  tryOnPollingProvider.overrideWithValue(_fast),
];

/// What the stage was last asked to draw, in place of the web view.
final List<TryOnStageSurfaceSpec> _drawn = <TryOnStageSurfaceSpec>[];

Widget _surface(BuildContext context, TryOnStageSurfaceSpec spec) {
  _drawn.add(spec);
  return const SizedBox.expand();
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 20));
  }
}

Future<void> _pump(
  WidgetTester tester, {
  Brightness brightness = Brightness.light,
  TargetPlatform platform = TargetPlatform.iOS,
  TryOnRepository? tryOn,
  BodyRepository body = const BodyRepositoryFake(),
  void Function(String?, String?)? onOrder,
  VoidCallback? onTakeMeasurements,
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
    // Taller than a phone, so the whole page is on screen to tap.
    size: size ?? Size(platform == TargetPlatform.iOS ? 393 : 412, 1300),
    overrides: _with(tryOn ?? _Look(), body: body),
  );
  if (settle) await _settle(tester);
}

int _swatches(WidgetTester tester, {required bool colour}) => tester
    .widgetList<AppSwatch>(find.byType(AppSwatch))
    .where((s) => (s.color != null) == colour)
    .length;

void main() {
  for (final platform in <TargetPlatform>[
    TargetPlatform.iOS,
    TargetPlatform.android,
  ]) {
    for (final brightness in Brightness.values) {
      group('TryOnScreen ${platform.name} ${brightness.name}', () {
        testWidgets('ready: the 3D stage, the fit read and Order This', (
          tester,
        ) async {
          await _pump(tester, brightness: brightness, platform: platform);
          expect(tester.takeException(), isNull);
          expect(find.byType(TryOnBodyStage), findsOneWidget);
          expect(_drawn.last.glbUrl, 'https://example.test/fitted.glb');
          for (final text in <String>[
            'Try On · Lagos',
            'Ade Couture',
            'Ankara Mermaid Dress',
            'Size 12 · Custom Hips',
            'Fabric',
            'Colour',
            'Original',
            'Ready in 14 days',
            '₦148,000',
            'Order This',
          ]) {
            expect(find.text(text), findsOneWidget, reason: text);
          }
          expect(find.byType(AppFitReadout), findsNWidgets(3));
          expect(find.text('Save'), findsNothing);
        });

        testWidgets('the order row ends the content, after the '
            'last row', (tester) async {
          await _pump(tester, brightness: brightness, platform: platform);
          expect(tester.takeException(), isNull);
          expect(
            find.descendant(
              of: find.byType(AppEndAction),
              matching: find.text('Order This'),
            ),
            findsOneWidget,
          );
          expect(
            find.descendant(
              of: find.byType(AppEndAction),
              matching: find.text('₦148,000'),
            ),
            findsOneWidget,
          );
          final bar = tester.getRect(find.byType(AppEndAction));
          expect(
            tester.getRect(find.text('Original')).bottom,
            lessThan(bar.top),
          );
        });

        testWidgets('no measurements hands off to Measure', (tester) async {
          final calls = <String>[];
          await _pump(
            tester,
            brightness: brightness,
            platform: platform,
            body: const BodyRepositoryFake(body: null),
            onTakeMeasurements: () => calls.add('measure'),
          );
          expect(find.text('No 3D body yet'), findsOneWidget);
          expect(find.byType(TryOnBodyStage), findsNothing);
          await tester.tap(find.text('Take Measurements'));
          expect(calls, <String>['measure']);
        });
      });
    }
  }

  testWidgets(
    'As Pictured and six fabrics, nine colours, Original first',
    (
      tester,
    ) async {
      await _pump(tester);
      expect(_swatches(tester, colour: false), kTryOnLoadingFabrics);
      expect(_swatches(tester, colour: true), kTryOnLoadingColours);
      for (final name in <String>[
        'As Pictured',
        'Plain Cotton',
        'Satin',
        'Velvet',
        'Lace',
        'Linen',
        'Ankara-Style Matte',
      ]) {
        expect(find.text(name), findsOneWidget, reason: name);
      }
      expect(
        tester.widgetList<AppSwatch>(find.byType(AppSwatch)).last.semanticLabel,
        'Lavender Mist',
      );
    },
  );

  testWidgets('a fabric and a colour re-material the garment in place', (
    tester,
  ) async {
    await _pump(tester);
    final loaded = _drawn.last;
    expect(loaded.appearance.fabric, isNull);
    expect(loaded.appearance.colourHex, isNull);

    await tester.tap(find.text('Satin'));
    await tester.pump();
    expect(_drawn.last.appearance.fabric!.id, 'satin');
    expect(_drawn.last.glbUrl, loaded.glbUrl);

    await tester.tap(find.bySemanticsLabel('Rose Dust').first);
    await tester.pump();
    expect(_drawn.last.appearance.colourHex, '#d9a7a8');
    expect(_drawn.last.appearance.script, contains('setRoughnessFactor'));
    expect(find.text('Rose Dust'), findsWidgets);

    await tester.tap(find.bySemanticsLabel('Original').first);
    await tester.pump();
    expect(_drawn.last.appearance.colourHex, isNull);
  });

  testWidgets('Order This carries the chosen fabric and colour', (
    tester,
  ) async {
    final orders = <(String?, String?)>[];
    await _pump(tester, onOrder: (f, c) => orders.add((f, c)));
    await tester.tap(find.text('Order This'));
    await tester.tap(find.text('Velvet'));
    await tester.pump();
    await tester.tap(find.bySemanticsLabel('Sage Mist').first);
    await tester.pump();
    await tester.tap(find.text('Order This'));
    expect(orders, <(String?, String?)>[(null, null), ('velvet', 'sage-mist')]);
  });

  testWidgets('a designer-described look offers its own, and Save keeps it', (
    tester,
  ) async {
    final repo = _Look(designerOptions: true);
    await _pump(tester, tryOn: repo);
    expect(
      _swatches(tester, colour: false),
      4,
    ); // As Pictured plus the designer's three
    // Original plus the designer's four colours.
    expect(_swatches(tester, colour: true), 5);
    expect(find.text('Ankara'), findsOneWidget);

    await tester.tap(find.text('Lace'));
    await tester.pump();
    await tester.tap(find.bySemanticsLabel('Rose Dust').first);
    await tester.pump();
    await tester.tap(find.text('Save'));
    await _settle(tester);
    expect((repo as TryOnRepositoryFake).saved.single, (
      postId: 'p1',
      fabricId: 'lace',
      colourId: 'rose',
    ));
  });

  group('loading', () {
    testWidgets('the skeleton has the loaded layout, counts and places', (
      tester,
    ) async {
      final pending = _PendingLook();
      await _pump(tester, tryOn: pending, settle: false);
      await tester.pump();
      expect(find.byType(FitBone), findsWidgets);
      expect(find.byType(TryOnBodyStage), findsNothing);
      final picture = tester.getRect(find.byType(TryOnPhotoFrame));
      final bones = tester.widgetList<FitBone>(find.byType(FitBone)).toList();
      final fabricBones = bones.where((b) => b.width == 88).length;
      final colourBones = bones
          .where((b) => b.width == 32 && b.height == 32)
          .length;
      expect(fabricBones, kTryOnLoadingFabrics);
      expect(colourBones, kTryOnLoadingColours);

      pending.completer.complete(await _Look().look('p1'));
      await _settle(tester);
      expect(find.byType(FitBone), findsNothing);
      expect(tester.getRect(find.byType(TryOnPhotoFrame)), picture);
      expect(_swatches(tester, colour: false), fabricBones);
      expect(_swatches(tester, colour: true), colourBones);
    });

    testWidgets('fitting shows the stage skeleton and says so, then ready', (
      tester,
    ) async {
      final repo = TryOnRepositoryFake()
        ..renderUnavailable = true
        ..fits.addAll(<TryOnFit>[
          const TryOnFit.processing(),
          const TryOnFit.processing(),
        ]);
      await _pump(tester, tryOn: repo, settle: false);
      await tester.pump();
      await tester.pump();
      expect(find.text('Fitting to your body'), findsOneWidget);
      // How long it takes, and that the shopper may leave and will be told.
      expect(
        find.text(
          'Your first try-on can take a few minutes while we build your '
          "body and fit the look. You can leave this screen; we'll let you "
          "know when it's ready.",
        ),
        findsOneWidget,
      );
      expect(find.byType(TryOnBodyStage), findsNothing);
      await _settle(tester);
      expect(find.text('Fitting to your body'), findsNothing);
      expect(find.byKey(const Key('try-on-fit-wait')), findsNothing);
      expect(find.byType(TryOnBodyStage), findsOneWidget);
      expect(repo.fitted.length, 3);
    });
  });

  group('states with no 3D body', () {
    testWidgets('a fit that answers no_measurements hands off to Measure', (
      tester,
    ) async {
      final calls = <String>[];
      await _pump(
        tester,
        tryOn: TryOnRepositoryFake()
          ..renderUnavailable = true
          ..noMeasurements = true,
        onTakeMeasurements: () => calls.add('measure'),
      );
      expect(find.text('No 3D body yet'), findsOneWidget);
      await tester.tap(find.text('Take Measurements'));
      expect(calls, <String>['measure']);
    });

    testWidgets('a garment still being made is a plain message, order open', (
      tester,
    ) async {
      final orders = <(String?, String?)>[];
      final repo = _Look(status: Garment3dStatus.processing);
      await _pump(tester, tryOn: repo, onOrder: (f, c) => orders.add((f, c)));
      expect(find.text('3D try on isn’t ready yet'), findsOneWidget);
      expect(find.byType(TryOnBodyStage), findsNothing);
      await tester.tap(find.text('Order This'));
      expect(orders, <(String?, String?)>[(null, null)]);
    });

    testWidgets('a fit that never finishes times out with Try Again', (
      tester,
    ) async {
      final repo = TryOnRepositoryFake()..renderUnavailable = true;
      for (var i = 0; i < 20; i++) {
        repo.fits.add(const TryOnFit.processing());
      }
      await _pump(tester, tryOn: repo, settle: false);
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 20));
      }
      expect(find.text('Fitting is taking longer than usual.'), findsOneWidget);
      repo.fits.clear();
      await tester.tap(find.text('Try Again'));
      await _settle(tester);
      expect(find.byType(TryOnBodyStage), findsOneWidget);
    });

    testWidgets('a failed load shows Try Again, which reloads', (tester) async {
      final repo = _BrokenLook();
      await _pump(tester, tryOn: repo);
      expect(find.text('This look could not be loaded.'), findsOneWidget);
      await tester.tap(find.text('Try Again'));
      await _settle(tester);
      expect(repo.calls, 2);
    });
  });

  for (final platform in <TargetPlatform>[
    TargetPlatform.iOS,
    TargetPlatform.android,
  ]) {
    testWidgets('${platform.name}: Pick Skin Tone opens the tone picker, and '
        'a chosen tone closes it and asks for the picture again', (
      tester,
    ) async {
      final looks = BodyLookRepositoryMemory();
      final repo = _Look(photo: true)
        ..noPerson = true
        ..noPersonNext = NoPersonError.chooseLook;
      _drawn.clear();
      await pumpFitScreen(
        tester,
        TryOnScreen(
          postId: 'p1',
          onBack: () {},
          onOrder: (_, _) {},
          onTakeMeasurements: () {},
          surfaceBuilder: _surface,
        ),
        brightness: Brightness.light,
        platform: platform,
        size: Size(platform == TargetPlatform.iOS ? 393 : 412, 1300),
        overrides: <Override>[
          ..._with(repo),
          bodyLookRepositoryProvider.overrideWithValue(looks),
        ],
      );
      await _settle(tester);
      expect(find.text('Pick Your Skin Tone'), findsOneWidget);
      final asked = repo.rendered.length;

      await tester.tap(find.text('Pick Skin Tone'));
      await _settle(tester);
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(BodyLookPicker), findsOneWidget);
      expect(find.text('Skin Tone'), findsOneWidget);

      // The server builds the picture once a tone is saved.
      repo.noPerson = false;
      await tester.ensureVisible(find.bySemanticsLabel('Deep'));
      await tester.tap(find.bySemanticsLabel('Deep'));
      await _settle(tester);
      await tester.pump(const Duration(milliseconds: 400));
      await _settle(tester);

      expect(looks.look.skinTone, 'deep');
      expect(looks.look.skinToneChosen, isTrue);
      expect(find.byType(BodyLookPicker), findsNothing);
      expect(repo.rendered.length, greaterThan(asked));
      expect(find.text('Pick Your Skin Tone'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('on an iPad in landscape the stage sits beside the controls', (
    tester,
  ) async {
    await _pump(tester, size: const Size(1194, 834));
    final stage = tester.getRect(find.byType(TryOnBodyStage));
    final bar = tester.getRect(find.byType(AppEndAction));
    final fabric = tester.getRect(find.text('Satin'));
    expect(stage.right, lessThanOrEqualTo(fabric.left));
    expect(stage.right, lessThanOrEqualTo(bar.left));
    expect(fabric.bottom, lessThanOrEqualTo(bar.top));
    expect(tester.takeException(), isNull);
  });

  testWidgets('on an iPad in portrait the stage is above the controls', (
    tester,
  ) async {
    await _pump(tester, size: const Size(744, 1133));
    final stage = tester.getRect(find.byType(TryOnBodyStage));
    expect(
      stage.bottom,
      lessThanOrEqualTo(tester.getRect(find.text('Satin')).top),
    );
    expect(tester.takeException(), isNull);
  });
}
