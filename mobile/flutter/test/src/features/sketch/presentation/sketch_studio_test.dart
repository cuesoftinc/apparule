import 'package:apparule/src/core/ui/skeleton.dart';
import 'package:apparule/src/features/profile/data/signed_in_viewer.dart';
import 'package:apparule/src/features/sketch/data/sketch_repository_fake.dart';
import 'package:apparule/src/features/sketch/domain/garment_sketch.dart';
import 'package:apparule/src/features/sketch/presentation/sketch_studio_screen.dart';
import 'package:apparule/src/features/sketch/presentation/sketch_studio_view_model.dart';
import 'package:apparule/src/features/tryon/domain/garment_3d.dart';
import 'package:apparule/src/features/tryon/presentation/try_on_body_stage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart' show Override;

import '../../../../helpers/icon_action.dart';
import '../../../../helpers/pump_app.dart';

const GarmentSketch _ready = GarmentSketch(
  id: 'sk-ready',
  title: 'Gele Gown',
  status: Garment3dStatus.ready,
  glbUrl: 'https://example.test/gown.glb',
  baseColour: '#d9a7a8',
);

const GarmentSketch _failed = GarmentSketch(
  id: 'sk-failed',
  title: 'Blurred Top',
  status: Garment3dStatus.failed,
);

late TryOnStageSurfaceSpec _drawn;

Widget _surface(BuildContext context, TryOnStageSurfaceSpec spec) {
  _drawn = spec;
  return const SizedBox.expand();
}

Future<void> _frames(WidgetTester tester, [int count = 6]) async {
  for (var i = 0; i < count; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

Future<void> _open(
  WidgetTester tester,
  SketchRepositoryFake repo, {
  SignedInViewer? viewer,
}) async {
  tester.view
    ..physicalSize = const Size(393, 2400)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpApp(
    SketchStudioScreen(onBack: () {}, surfaceBuilder: _surface),
    sketchRepository: repo,
    signedInViewer: viewer,
    overrides: <Override>[
      sketchPollIntervalProvider.overrideWithValue(
        const Duration(milliseconds: 100),
      ),
    ],
  );
  await _frames(tester);
}

Future<void> _scribble(WidgetTester tester) async {
  final canvas = find.bySemanticsLabel('Sketch canvas');
  final gesture = await tester.startGesture(tester.getCenter(canvas));
  await gesture.moveBy(const Offset(40, 30));
  await gesture.moveBy(const Offset(20, 10));
  await gesture.up();
  await tester.pump();
}

void main() {
  testWidgets('lists the sketches with their status', (tester) async {
    await _open(tester, SketchRepositoryFake(sketches: [_ready, _failed]));
    expect(find.text('Gele Gown'), findsOneWidget);
    expect(find.text('Blurred Top'), findsOneWidget);
    expect(find.text('Ready'), findsOneWidget);
    expect(find.text('Failed'), findsOneWidget);
  });

  testWidgets('an empty list says so', (tester) async {
    await _open(tester, SketchRepositoryFake());
    expect(find.text('Your sketches will show here.'), findsOneWidget);
  });

  testWidgets('the list is a skeleton of its rows while it loads', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(393, 2400)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpApp(
      SketchStudioScreen(onBack: () {}, surfaceBuilder: _surface),
      sketchRepository: SketchRepositoryFake(sketches: [_ready, _failed]),
    );
    expect(find.byType(Skeleton), findsWidgets);
    await _frames(tester);
    expect(find.byType(Skeleton), findsNothing);
  });

  testWidgets('a drawn sketch is sent as a PNG and polls to ready', (
    tester,
  ) async {
    final repo = SketchRepositoryFake();
    await _open(tester, repo);
    await _scribble(tester);
    await tester.enterText(find.byType(EditableText).first, 'Wrap Dress');
    await tester.tap(find.text('Women'));
    await tester.pump();

    await tester.runAsync(() async {
      await tester.tap(find.text('Make 3D Garment'));
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await _frames(tester);

    expect(repo.created, hasLength(1));
    expect(repo.created.single.title, 'Wrap Dress');
    expect(repo.created.single.wearerHint, 'female');
    expect(repo.created.single.bytes, greaterThan(80));
    expect(find.text('Wrap Dress'), findsOneWidget);

    // The list reads again until the sketch is ready, then stops.
    await _frames(tester, 12);
    expect(find.text('Ready'), findsOneWidget);
    expect(find.text('Queued'), findsNothing);
    expect(find.text('Making 3D'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('nothing drawn or named is not sent', (tester) async {
    final repo = SketchRepositoryFake();
    await _open(tester, repo);
    await tester.tap(find.text('Make 3D Garment'));
    await tester.pump();
    expect(find.text('Draw or upload a sketch first.'), findsOneWidget);

    await _scribble(tester);
    await tester.tap(find.text('Make 3D Garment'));
    await tester.pump();
    expect(find.text('Give the sketch a name.'), findsOneWidget);
    expect(repo.created, isEmpty);
  });

  testWidgets('undo and clear take the drawing back', (tester) async {
    await _open(tester, SketchRepositoryFake());
    await _scribble(tester);
    await _scribble(tester);
    await tester.tap(iconAction('Undo'));
    await tester.pump();
    await tester.tap(iconAction('Clear'));
    await tester.pump();
    await tester.tap(find.text('Make 3D Garment'));
    await tester.pump();
    expect(find.text('Draw or upload a sketch first.'), findsOneWidget);
  });

  testWidgets('an uploaded sketch is sent in place of the canvas', (
    tester,
  ) async {
    final repo = SketchRepositoryFake();
    await _open(tester, repo);
    await tester.runAsync(() async {
      await tester.tap(find.text('Upload Sketch'));
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await _frames(tester);
    expect(find.text('Sketch uploaded'), findsOneWidget);
    await tester.enterText(find.byType(EditableText).first, 'Photo Sketch');
    await tester.runAsync(() async {
      await tester.tap(find.text('Make 3D Garment'));
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await _frames(tester);
    expect(repo.created.single.title, 'Photo Sketch');
    expect(repo.created.single.bytes, greaterThan(0));
  });

  testWidgets('a ready sketch previews in the stage and attaches to a post', (
    tester,
  ) async {
    final repo = SketchRepositoryFake(sketches: [_ready]);
    await _open(
      tester,
      repo,
      viewer: const SignedInViewer(
        id: 'acc-iyabo',
        username: 'iyabo.asooke',
        displayName: 'Iyabo Asooke',
        isDesigner: true,
      ),
    );
    await tester.tap(find.text('Gele Gown'));
    await _frames(tester);
    expect(find.byType(TryOnBodyStage), findsOneWidget);
    expect(_drawn.glbUrl, 'https://example.test/gown.glb');

    await tester.tap(find.text('Attach to a Post'));
    await _frames(tester);
    expect(find.text('Choose a Post'), findsOneWidget);
    await tester.tap(find.byType(Image).first);
    await _frames(tester);
    expect(repo.attached, hasLength(1));
    expect(repo.attached.single.sketchId, 'sk-ready');
    expect(find.text('Attached. Try On is on for that post.'), findsOneWidget);
  });

  testWidgets('a sketch still being made cannot be opened', (tester) async {
    await _open(
      tester,
      SketchRepositoryFake(
        advances: false,
        sketches: const [
          GarmentSketch(
            id: 'sk-q',
            title: 'Queued One',
            status: Garment3dStatus.queued,
          ),
        ],
      ),
    );
    await tester.tap(find.text('Queued One'));
    await _frames(tester, 1);
    expect(find.text('Queued'), findsOneWidget);
    expect(find.byType(TryOnBodyStage), findsNothing);
  });
}
