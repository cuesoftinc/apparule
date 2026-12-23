import 'dart:async';

import 'package:apparule/src/core/ui/body_viewer.dart';
import 'package:apparule/src/core/ui/empty_state.dart';
import 'package:apparule/src/features/body/data/body_repository.dart';
import 'package:apparule/src/features/body/data/body_repository_fake.dart';
import 'package:apparule/src/features/body/domain/body_profile.dart';
import 'package:apparule/src/features/body/presentation/body_3d.dart';
import 'package:apparule/src/features/body/presentation/body_look_picker.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../helpers/pump_app.dart';

class _Surface {
  final List<BodyViewerSurfaceSpec> specs = <BodyViewerSurfaceSpec>[];

  Widget build(BuildContext context, BodyViewerSurfaceSpec spec) {
    specs.add(spec);
    return const SizedBox.expand(key: Key('surface'));
  }
}

class _Body extends BodyRepositoryFake {
  _Body(this.read) : super();

  final Future<Body3DModel?> Function() read;

  @override
  Future<Body3DModel?> body3d() => read();
}

class _Building extends BodyBuilding {
  @override
  bool build() => true;
}

Future<void> _pump(
  WidgetTester tester,
  BodyRepository repo, {
  _Surface? surface,
  VoidCallback? onMeasure,
}) => tester.pumpApp(
  Body3D(
    surfaceBuilder: (surface ?? _Surface()).build,
    onMeasure: onMeasure,
  ),
  overrides: [bodyRepositoryProvider.overrideWithValue(repo)],
);

class _Looks implements BodyLookRepository {
  final List<BodyLookChange> saved = <BodyLookChange>[];

  /// The look the saved changes add up to, as the server keeps it.
  BodyLook get look {
    var look = BodyLook.neutral;
    for (final change in saved) {
      look = BodyLook(
        hair: change.hair ?? look.hair,
        hairColour: change.hairColour ?? look.hairColour,
        skinTone: change.skinTone ?? look.skinTone,
        skinToneChosen: look.skinToneChosen || change.skinTone != null,
      );
    }
    return look;
  }

  /// How many times the look was read.
  int loads = 0;

  /// The next reads fail while this many are left.
  int failNext = 0;

  @override
  Future<BodyLook> load() async {
    loads++;
    if (failNext > 0) {
      failNext--;
      throw StateError('offline');
    }
    return look;
  }

  @override
  Future<BodyLook> save(BodyLookChange change) async {
    saved.add(change);
    return look;
  }
}

/// A repository whose look follows what the picker saves, as the server's does.
class _Following extends BodyRepositoryFake {
  _Following(this.looks);

  final _Looks looks;
  int reads = 0;

  @override
  Future<Body3DModel?> body3d() async {
    reads++;
    return Body3DModel(
      url: 'https://x/body-$reads.glb',
      key: 'k$reads',
      sex: 'men',
      look: looks.look,
    );
  }
}

void main() {
  testWidgets('loading draws the stage skeleton, not a spinner', (
    tester,
  ) async {
    await _pump(tester, _Body(() => Completer<Body3DModel?>().future));
    expect(find.byKey(const Key('body3d-loading')), findsOneWidget);
    expect(find.byType(BodyFigureSkeleton), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });

  testWidgets(
    'a fitted body goes to the viewer, aimed and reset from outside',
    (
      tester,
    ) async {
      final surface = _Surface();
      final aim = ValueNotifier<(BodyViewAngle, int)>((BodyViewAngle.front, 0));
      addTearDown(aim.dispose);
      await tester.pumpApp(
        ValueListenableBuilder<(BodyViewAngle, int)>(
          valueListenable: aim,
          builder: (context, value, _) => Body3D(
            surfaceBuilder: surface.build,
            angle: value.$1,
            resetCount: value.$2,
          ),
        ),
        overrides: [
          bodyRepositoryProvider.overrideWithValue(
            const BodyRepositoryFake(
              model: Body3DModel(url: 'https://x/body.glb', key: 'k'),
            ),
          ),
        ],
      );
      await tester.pump();
      await tester.pump();
      expect(surface.specs.last.modelSource, 'https://x/body.glb');
      aim.value = (BodyViewAngle.side, 0);
      await tester.pump();
      expect(surface.specs.last.angle, BodyViewAngle.side);
      aim.value = (BodyViewAngle.front, 1);
      await tester.pump();
      expect(surface.specs.last.angle, BodyViewAngle.front);
      expect(surface.specs.last.resetCount, 1);
    },
  );

  testWidgets('a body being fitted says so on the stage skeleton', (
    tester,
  ) async {
    final pending = Completer<Body3DModel?>();
    await tester.pumpApp(
      const Body3D(),
      overrides: [
        bodyRepositoryProvider.overrideWithValue(_Body(() => pending.future)),
        bodyBuildingProvider.overrideWith(_Building.new),
      ],
    );
    expect(find.byKey(const Key('body3d-loading')), findsOneWidget);
    expect(find.text('Building your 3D body'), findsOneWidget);
    pending.complete(null);
    await tester.pumpAndSettle();
  });

  testWidgets('no measurements shows the empty state and its action', (
    tester,
  ) async {
    var tapped = 0;
    await _pump(
      tester,
      const BodyRepositoryFake(body: null),
      onMeasure: () => tapped++,
    );
    await tester.pumpAndSettle();
    expect(find.byType(EmptyState), findsOneWidget);
    expect(find.text('No 3D body yet'), findsOneWidget);
    await tester.tap(find.text('Take Measurements'));
    expect(tapped, 1);
  });

  testWidgets('an error shows Retry, which reads again', (tester) async {
    var calls = 0;
    await _pump(
      tester,
      _Body(() async {
        calls++;
        if (calls == 1) throw StateError('down');
        return null;
      }),
    );
    await tester.pumpAndSettle();
    expect(find.text('Your 3D body could not be loaded.'), findsOneWidget);
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(calls, 2);
    expect(find.byType(EmptyState), findsOneWidget);
  });

  group('the look picker', () {
    Future<_Looks> pumpLook(WidgetTester tester, {bool open = true}) async {
      final looks = _Looks();
      await tester.pumpApp(
        SingleChildScrollView(
          child: Column(
            children: [
              Body3D(surfaceBuilder: _Surface().build),
              const BodyLookRow(),
            ],
          ),
        ),
        overrides: [
          bodyRepositoryProvider.overrideWithValue(_Following(looks)),
          bodyLookRepositoryProvider.overrideWithValue(looks),
        ],
      );
      await tester.pump();
      await tester.pump();
      if (open) {
        await tester.tap(find.byKey(const Key('body-look-row')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
      }
      return looks;
    }

    Future<void> tapInSheet(WidgetTester tester, Finder finder) async {
      await tester.ensureVisible(finder);
      await tester.tap(finder);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
    }

    testWidgets('is only drawn where the row is mounted', (tester) async {
      await _pump(tester, const BodyRepositoryFake());
      await tester.pump();
      await tester.pump();
      expect(find.byKey(const Key('body-look-row')), findsNothing);
    });

    testWidgets('a row under the body says what it wears, or asks for a tone', (
      tester,
    ) async {
      await pumpLook(tester, open: false);
      expect(find.text('Hair and Skin'), findsOneWidget);
      expect(find.text('Choose your skin tone'), findsOneWidget);
    });

    testWidgets('the sheet offers every style and asks for the tone once', (
      tester,
    ) async {
      await pumpLook(tester);
      expect(find.byType(BodyLookPicker), findsOneWidget);
      for (final label in <String>[
        'Afro',
        'Locs',
        'Braids',
        'Low Cut',
        'Fade',
        'Bald',
        'Hijab',
        'Head Wrap',
      ]) {
        expect(find.text(label), findsOneWidget);
      }
      expect(find.byKey(const Key('skin-ask')), findsOneWidget);
      expect(find.bySemanticsLabel('Very Light'), findsOneWidget);
      expect(find.bySemanticsLabel('Ebony'), findsOneWidget);
    });

    testWidgets('a choice is saved and the body is read again', (tester) async {
      final looks = await pumpLook(tester);
      await tapInSheet(tester, find.text('Fade'));
      expect(looks.saved.single.hair, 'fade');
      await tapInSheet(tester, find.bySemanticsLabel('Deep'));
      expect(looks.saved.last.skinTone, 'deep');
      expect(find.byKey(const Key('skin-ask')), findsNothing);
    });

    testWidgets('the row opens the picker while the body is still built', (
      tester,
    ) async {
      final looks = _Looks();
      await tester.pumpApp(
        const SingleChildScrollView(child: BodyLookRow()),
        overrides: [
          bodyRepositoryProvider.overrideWithValue(
            _Body(() => Completer<Body3DModel?>().future),
          ),
          bodyLookRepositoryProvider.overrideWithValue(looks),
        ],
      );
      await tester.pump();
      await tester.pump();
      await tester.tap(find.byKey(const Key('body-look-row')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(BodyLookPicker), findsOneWidget);
      await tapInSheet(tester, find.bySemanticsLabel('Ebony'));
      expect(looks.saved.single.skinTone, 'ebony');
      // Opened from the row, the sheet stays for the other choices.
      expect(find.byType(BodyLookPicker), findsOneWidget);
      expect(find.byKey(const Key('skin-ask')), findsNothing);
      // The look the save answered is kept: no second read, and the body
      // nobody shows is neither read nor built.
      expect(looks.loads, 1);
    });

    testWidgets('a look that cannot be read says so, and Retry reads it', (
      tester,
    ) async {
      final looks = _Looks()..failNext = 1;
      await tester.pumpApp(
        const SingleChildScrollView(child: BodyLookRow()),
        overrides: [bodyLookRepositoryProvider.overrideWithValue(looks)],
      );
      await tester.pump();
      await tester.pump();
      expect(find.byKey(const Key('body-look-row-failed')), findsOneWidget);
      expect(find.text('Your look could not be loaded.'), findsOneWidget);
      await tester.tap(find.text('Retry'));
      await tester.pump();
      await tester.pump();
      expect(looks.loads, 2);
      expect(find.byKey(const Key('body-look-row')), findsOneWidget);
    });

    testWidgets('a wrap is coloured with fabrics, and bald has no colour', (
      tester,
    ) async {
      await pumpLook(tester);
      expect(find.text('Hair Colour'), findsOneWidget);
      await tapInSheet(tester, find.text('Hijab'));
      expect(find.text('Fabric'), findsOneWidget);
      expect(find.bySemanticsLabel('Navy'), findsOneWidget);
      await tapInSheet(tester, find.text('Bald'));
      expect(find.text('Hair Colour'), findsNothing);
      expect(find.text('Fabric'), findsNothing);
    });
  });
}
