import 'dart:async';
import 'dart:io';

import 'package:apparule/src/app/app.dart';
import 'package:apparule/src/core/sample/sample_viewer.dart';
import 'package:apparule/src/core/theme/theme_mode_controller.dart';
import 'package:apparule/src/core/utils/capture_pose.dart';
import 'package:apparule/src/features/auth/data/age_consent_repository_fake.dart';
import 'package:apparule/src/features/auth/data/auth_repository_fake.dart';
import 'package:apparule/src/features/measurements/data/camera_service.dart';
import 'package:apparule/src/features/measurements/data/camera_service_fake.dart';
import 'package:apparule/src/features/measurements/domain/capture_photo.dart';
import 'package:apparule/src/features/profile/data/profile_repository.dart';
import 'package:apparule/src/features/profile/domain/body_choice.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart' show ThemeMode;

import '../test/helpers/boot_app.dart';
import '../test/helpers/in_memory_persistence.dart';

/// Plays the landing's Body Capture and Measurements clips over the sample
/// world while the host records the simulator (`tool/landing_clips.sh`). The
/// host starts recording on `CLIPS READY` and releases the test with the go
/// file; `CLIPS MARK` lines carry the epoch milliseconds the host trims on.
const String _goFile = String.fromEnvironment(
  'CLIPS_GO',
  defaultValue: '/private/tmp/landing-clips.go',
);

/// The sample camera behind a wrapper, so the capture screen shows no dev
/// QC selector.
class _RecordCamera implements CameraService {
  final CameraServiceFake _inner = CameraServiceFake()..body = BodyChoice.women;
  @override
  bool get isReady => _inner.isReady;
  @override
  Future<void> initialize({
    bool audio = false,
    CameraFacing facing = CameraFacing.front,
  }) => _inner.initialize(audio: audio, facing: facing);
  @override
  CameraFacing get facing => _inner.facing;
  @override
  bool get canFlip => false;
  @override
  Future<CameraFacing> flip() async => _inner.facing;
  @override
  Widget buildPreview({CapturePose pose = CapturePose.front}) =>
      _inner.buildPreview(pose: pose);
  @override
  Future<CapturePhoto> takePhoto({CapturePose pose = CapturePose.front}) =>
      _inner.takePhoto(pose: pose);
  @override
  Future<void> release() => _inner.release();
}

late IntegrationTestWidgetsFlutterBinding _binding;
final Stopwatch _clock = Stopwatch()..start();
int _pointers = 0;

/// Touches go in as device events, so the test binding paints no pointer
/// marker over the recording.
void _send(PointerEvent event) => _binding.handlePointerEventForSource(event);

Future<void> _tap(WidgetTester tester, Finder finder) async {
  final at = tester.getCenter(finder.first);
  final id = ++_pointers;
  _send(PointerDownEvent(pointer: id, position: at, timeStamp: _clock.elapsed));
  await _wait(tester, 70);
  _send(PointerUpEvent(pointer: id, position: at, timeStamp: _clock.elapsed));
  await _wait(tester, 16);
}

void _log(String line) => debugPrint('CLIPS $line');

Future<void> _wait(WidgetTester tester, int ms) =>
    tester.pump(Duration(milliseconds: ms));

Future<void> _waitFor(
  WidgetTester tester,
  Finder finder, {
  int timeoutMs = 20000,
}) async {
  final stop = DateTime.now().add(Duration(milliseconds: timeoutMs));
  while (finder.evaluate().isEmpty) {
    if (DateTime.now().isAfter(stop)) {
      final shown = find
          .byType(Text)
          .evaluate()
          .map((e) => (e.widget as Text).data)
          .whereType<String>()
          .join(' | ');
      throw StateError('not found: $finder; on screen: $shown');
    }
    await _wait(tester, 100);
  }
}

void _mark(String clip, String name) =>
    _log('MARK $clip $name ${DateTime.now().millisecondsSinceEpoch}');

Future<void> _scroll(WidgetTester tester, double by, int ms, Offset at) async {
  final id = ++_pointers;
  _send(PointerDownEvent(pointer: id, position: at, timeStamp: _clock.elapsed));
  const stepMs = 16;
  final steps = ms ~/ stepMs;
  var position = at;
  for (var i = 0; i < steps; i++) {
    final next = position.translate(0, -by / steps);
    _send(
      PointerMoveEvent(
        pointer: id,
        position: next,
        delta: next - position,
        timeStamp: _clock.elapsed,
      ),
    );
    position = next;
    await _wait(tester, stepMs);
  }
  _send(
    PointerUpEvent(pointer: id, position: position, timeStamp: _clock.elapsed),
  );
  await _wait(tester, 16);
}

Future<void> _boot(WidgetTester tester, {required bool dark}) async {
  WidgetsApp.debugAllowBannerOverride = false;
  await tester.pumpWidget(const SizedBox.shrink());
  final persistence = InMemoryPersistenceService()
    ..sessionToken = AuthRepositoryFake.fakeSessionToken;
  await pumpBootedApp(
    tester,
    settle: false,
    viewerPersona: ViewerPersona.parse('shopper'),
    cameraService: _RecordCamera(),
    persistenceService: persistence,
    preferences: <String, Object>{
      AgeConsentRepositoryFake.doneKeyFor(AuthRepositoryFake.seedSession.uid):
          true,
    },
  );
  final container = ProviderScope.containerOf(
    tester.element(find.byType(ApparuleApp)),
  );
  await container
      .read(themeModeControllerProvider.notifier)
      .set(dark ? ThemeMode.dark : ThemeMode.light);
  // The landing shows the chosen woman: her guide, her photographs.
  await container
      .read(profileRepositoryProvider)
      .setBodyChoice(BodyChoice.women);
  await _waitFor(tester, find.text('Maison Adaora'));
  await _wait(tester, 800);
}

Future<void> _openCapture(WidgetTester tester) async {
  unawaited(routerOf(tester).push<void>('/capture'));
  await _waitFor(tester, find.text('Ready to Capture'));
}

Future<void> _capture(WidgetTester tester, String clip) async {
  await _openCapture(tester);
  await tester.runAsync(
    () => precacheImage(
      const AssetImage('assets/seed/dev/sample_side.png'),
      tester.element(find.byType(ApparuleApp)),
    ),
  );
  await _wait(tester, 1500);
  _mark(clip, 'START');
  await _wait(tester, 1800);
  await _tap(tester, find.text('Timer 5s'));
  await _waitFor(
    tester,
    find.text('Turn your right side to the camera'),
    timeoutMs: 10000,
  );
  await _wait(tester, 1000);
  _mark(clip, 'END');
}

Future<void> _measurements(WidgetTester tester, String clip) async {
  await _openCapture(tester);
  await _wait(tester, 800);
  await _tap(tester, find.bySemanticsLabel('Take Photo'));
  await _waitFor(tester, find.text('Turn your right side to the camera'));
  await _wait(tester, 800);
  _mark(clip, 'START');
  await _wait(tester, 1000);
  await _tap(tester, find.bySemanticsLabel('Take Photo'));
  await _waitFor(tester, find.text('Your Measurements'));
  await _wait(tester, 1600);
  // the page ends with its Save to Vault button (#685): scroll down to it
  final save = find.bySemanticsLabel(RegExp('Save to Vault'));
  for (var i = 0; i < 6 && save.hitTestable().evaluate().isEmpty; i++) {
    await _scroll(tester, 280, 1000, const Offset(200, 500));
    await _wait(tester, 400);
  }
  await _wait(tester, 400);
  await _tap(tester, save.hitTestable());
  await _waitFor(tester, find.bySemanticsLabel(RegExp('Measured Today')));
  await _wait(tester, 1000);
  _mark(clip, 'END');
}

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  _binding = binding;
  binding
    ..framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive
    ..shouldPropagateDevicePointerEvents = true;

  testWidgets('landing clips', (tester) async {
    final semantics = tester.ensureSemantics();
    _log('READY');
    await tester.runAsync(() async {
      while (!File(_goFile).existsSync()) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
    });
    for (final theme in <String>['light', 'dark']) {
      final dark = theme == 'dark';
      // a warm pass settles the first-frame work before each recorded take
      await _boot(tester, dark: dark);
      await _capture(tester, 'warm-capture-$theme');
      await _boot(tester, dark: dark);
      await _measurements(tester, 'warm-measurements-$theme');
      await _boot(tester, dark: dark);
      await _capture(tester, 'capture-$theme');
      await _boot(tester, dark: dark);
      await _measurements(tester, 'measurements-$theme');
    }
    _log('DONE');
    semantics.dispose();
  }, timeout: const Timeout(Duration(minutes: 20)));
}
