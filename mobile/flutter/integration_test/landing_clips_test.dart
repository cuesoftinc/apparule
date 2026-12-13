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
import 'package:apparule/src/features/orders/data/order_repository_fake.dart';
import 'package:apparule/src/features/orders/data/request_draft_store.dart';
import 'package:apparule/src/features/profile/data/profile_repository.dart';
import 'package:apparule/src/features/profile/domain/body_choice.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart' show ThemeMode;

import '../test/helpers/boot_app.dart';
import '../test/helpers/in_memory_persistence.dart';

/// Plays every recorded landing clip over the sample world while the host
/// records the simulator (`tool/landing_clips.sh`). The host starts recording
/// on `CLIPS READY` and releases the test with the go file; `CLIPS MARK` lines
/// carry the epoch milliseconds the host trims on.
const String _goFile = String.fromEnvironment(
  'CLIPS_GO',
  defaultValue: '/private/tmp/landing-clips.go',
);

/// Comma-separated clip ids to play; empty plays them all.
const String _only = String.fromEnvironment('CLIPS_ONLY');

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

/// The longest vertical scroll on screen: the page's own.
ScrollPosition _page(WidgetTester tester) => find
    .byType(Scrollable)
    .evaluate()
    .map((element) => (element as StatefulElement).state as ScrollableState)
    .map((state) => state.position)
    .where((position) => position.axis == Axis.vertical)
    .reduce((a, b) => a.maxScrollExtent >= b.maxScrollExtent ? a : b);

/// Flings the page by [by] until it rests at its end (or its top when [by]
/// is negative), as a thumb would.
Future<void> _flingToEdge(WidgetTester tester, double by, Offset at) async {
  bool atEdge() {
    final page = _page(tester);
    return by > 0
        ? page.pixels >= page.maxScrollExtent - 1
        : page.pixels <= page.minScrollExtent + 1;
  }

  for (var i = 0; i < 8 && !atEdge(); i++) {
    await _scroll(tester, by, 220, at);
    await _wait(tester, 450);
  }
}

Future<void> _boot(
  WidgetTester tester, {
  required bool dark,
  String persona = 'shopper',
  RequestDraft? draft,
}) async {
  WidgetsApp.debugAllowBannerOverride = false;
  await tester.pumpWidget(const SizedBox.shrink());
  final persistence = InMemoryPersistenceService()
    ..sessionToken = AuthRepositoryFake.fakeSessionToken;
  if (draft != null) await RequestDraftStore(persistence).write(draft);
  await pumpBootedApp(
    tester,
    settle: false,
    viewerPersona: ViewerPersona.parse(persona),
    // the seeded orders seen from the persona's own side
    orderRepository: OrderRepositoryFake(
      viewer: ViewerPersona.parse(persona).username,
    ),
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
  if (persona == 'shopper') {
    await _waitFor(tester, find.text('Maison Adaora'));
  } else {
    await _wait(tester, 1500);
  }
  await _wait(tester, 800);
}

Future<void> _openCapture(WidgetTester tester) async {
  unawaited(routerOf(tester).push<void>('/capture'));
  await _waitFor(tester, find.text('Ready to Capture'));
}

Future<void> _capture(
  WidgetTester tester,
  String clip, {
  required bool dark,
}) async {
  await _boot(tester, dark: dark);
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

Future<void> _measurements(
  WidgetTester tester,
  String clip, {
  required bool dark,
}) async {
  await _boot(tester, dark: dark);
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

/// Review Your Request with Need By and Budget filled, Submit Request, then
/// Request Sent. The app's own saved draft opens the stepper on its review.
Future<void> _request(
  WidgetTester tester,
  String clip, {
  required bool dark,
}) async {
  await _boot(
    tester,
    dark: dark,
    draft: RequestDraft(
      postId: 'post-ifeoma-lace-gown',
      idempotencyKey: 'landing-clip-request',
      step: 2,
      notes:
          'Long sleeves in the same lace, and a veil to the floor. '
          'Fitting by video, please.',
      budget: '2000',
      needBy: DateTime(2027, 1, 22),
    ),
  );
  unawaited(routerOf(tester).push<void>('/request/post-ifeoma-lace-gown'));
  await _waitFor(tester, find.text('Submit Request'));
  await _wait(tester, 1200);
  _mark(clip, 'START');
  await _wait(tester, 1700);
  await _tap(tester, find.text('Submit Request'));
  await _waitFor(tester, find.text('Request Sent'));
  await _wait(tester, 2200);
  _mark(clip, 'END');
}

/// Kemi Aso-Ebi House's profile: Follow turns to Following.
Future<void> _designerProfile(
  WidgetTester tester,
  String clip, {
  required bool dark,
}) async {
  await _boot(tester, dark: dark);
  unawaited(routerOf(tester).push<void>('/profile/kemi.asoebi'));
  await _waitFor(tester, find.text('Kemi Aso-Ebi House'));
  await _waitFor(tester, find.text('Follow'));
  await _wait(tester, 1500);
  _mark(clip, 'START');
  await _wait(tester, 2000);
  await _tap(tester, find.text('Follow'));
  await _waitFor(tester, find.text('Following'));
  await _wait(tester, 3400);
  _mark(clip, 'END');
}

/// Designer Orders (As Designer), the In Progress order, Mark Shipped, then
/// the status moves to Shipped.
Future<void> _orders(
  WidgetTester tester,
  String clip, {
  required bool dark,
}) async {
  await _boot(tester, dark: dark, persona: 'designer');
  routerOf(tester).go('/orders');
  await _waitFor(tester, find.text('As Designer'));
  await _tap(tester, find.text('As Designer'));
  await _waitFor(tester, find.text('In Progress'));
  await _wait(tester, 1500);
  _mark(clip, 'START');
  await _wait(tester, 700);
  // the View Order of the card that carries the In Progress badge
  final badgeY = tester.getCenter(find.text('In Progress').first).dy;
  final views = find.text('View Order');
  final view = views.evaluate().toList().indexWhere(
    (element) => tester.getCenter(find.byWidget(element.widget)).dy > badgeY,
  );
  await _tap(tester, views.at(view));
  await _waitFor(tester, find.text('Customer · temi.adeyemi'));
  await _wait(tester, 800);
  // the state's action ends the detail's content: scroll down to it
  await _flingToEdge(tester, 420, const Offset(200, 600));
  await _wait(tester, 300);
  await _tap(tester, find.text('Mark Shipped').hitTestable());
  await _waitFor(tester, find.text('Tracking Number (Optional)'));
  await _wait(tester, 400);
  _mark(clip, 'SHEET');
  await _wait(tester, 1000);
  await _tap(tester, find.text('Mark Shipped').hitTestable().last);
  final shipped = find.text('Mark Shipped');
  final stop = DateTime.now().add(const Duration(seconds: 10));
  while (shipped.evaluate().isNotEmpty && DateTime.now().isBefore(stop)) {
    await _wait(tester, 100);
  }
  await _wait(tester, 400);
  // back to the top, where the order's status now reads Shipped
  await _flingToEdge(tester, -420, const Offset(200, 250));
  await _wait(tester, 900);
  _mark(clip, 'END');
}

/// Account and Data, Measurement Vault, scrolled to its end.
Future<void> _vault(
  WidgetTester tester,
  String clip, {
  required bool dark,
}) async {
  await _boot(tester, dark: dark);
  routerOf(tester).go('/settings');
  await _wait(tester, 300);
  unawaited(routerOf(tester).push<void>('/settings/account'));
  await _waitFor(tester, find.text('Measurement Vault'));
  await _wait(tester, 1200);
  _mark(clip, 'START');
  await _wait(tester, 1500);
  await _tap(tester, find.text('Measurement Vault'));
  await _waitFor(tester, find.text('Your Measurements'));
  await _wait(tester, 1400);
  await _flingToEdge(tester, 380, const Offset(200, 600));
  await _wait(tester, 1800);
  _mark(clip, 'END');
}

/// Atelier Ifeoma's lace gown reel, then one swipe to Kemi Aso-Ebi House's.
Future<void> _reels(
  WidgetTester tester,
  String clip, {
  required bool dark,
}) async {
  await _boot(tester, dark: dark);
  routerOf(tester).go('/reels');
  await _waitFor(tester, find.text('Atelier Ifeoma'));
  await _wait(tester, 1500);
  _mark(clip, 'START');
  await _wait(tester, 1700);
  await _scroll(tester, 520, 260, const Offset(200, 520));
  await _waitFor(tester, find.text('Kemi Aso-Ebi House').hitTestable());
  await _wait(tester, 2600);
  _mark(clip, 'END');
}

/// The clips in the order the host's loop encodes them.
typedef _Walk =
    Future<void> Function(
      WidgetTester tester,
      String clip, {
      required bool dark,
    });

final Map<String, _Walk> _clips = <String, _Walk>{
  'capture': _capture,
  'measurements': _measurements,
  'request': _request,
  'designer-profile': _designerProfile,
  'orders': _orders,
  'vault': _vault,
  'reels-ios': _reels,
};

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  _binding = binding;
  binding
    ..framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive
    ..shouldPropagateDevicePointerEvents = true;

  testWidgets('landing clips', (tester) async {
    final semantics = tester.ensureSemantics();
    final only = _only.isEmpty ? _clips.keys.toSet() : _only.split(',').toSet();
    _log('READY');
    await tester.runAsync(() async {
      while (!File(_goFile).existsSync()) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
    });
    for (final theme in <String>['light', 'dark']) {
      final dark = theme == 'dark';
      for (final MapEntry(key: clip, value: play) in _clips.entries) {
        if (!only.contains(clip)) continue;
        // a warm pass settles the first-frame work before each recorded take
        await play(tester, 'warm-$clip-$theme', dark: dark);
        await play(tester, '$clip-$theme', dark: dark);
      }
    }
    _log('DONE');
    semantics.dispose();
  }, timeout: const Timeout(Duration(minutes: 60)));
}
