import 'dart:async';

import 'package:apparule/src/core/ui/body_viewer.dart';
import 'package:apparule/src/core/ui/empty_state.dart';
import 'package:apparule/src/features/body/data/body_repository.dart';
import 'package:apparule/src/features/body/data/body_repository_fake.dart';
import 'package:apparule/src/features/body/domain/body_profile.dart';
import 'package:apparule/src/features/body/presentation/body_3d.dart';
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

void main() {
  testWidgets('loading draws the stage skeleton, not a spinner', (
    tester,
  ) async {
    await _pump(tester, _Body(() => Completer<Body3DModel?>().future));
    expect(find.byKey(const Key('body3d-loading')), findsOneWidget);
    expect(find.byType(BodyFigureSkeleton), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });

  testWidgets('a fitted body goes to the viewer, which can be reset', (
    tester,
  ) async {
    final surface = _Surface();
    await _pump(
      tester,
      const BodyRepositoryFake(
        model: Body3DModel(url: 'https://x/body.glb', key: 'k'),
      ),
      surface: surface,
    );
    await tester.pump();
    await tester.pump();
    expect(surface.specs.last.modelSource, 'https://x/body.glb');
    await tester.tap(find.text('Side'));
    await tester.pump();
    expect(surface.specs.last.angle, BodyViewAngle.side);
    await tester.tap(find.text('Reset View'));
    await tester.pump();
    expect(surface.specs.last.angle, BodyViewAngle.front);
    expect(surface.specs.last.resetCount, 1);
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
}
