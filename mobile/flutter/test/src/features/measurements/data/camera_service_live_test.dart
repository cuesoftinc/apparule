import 'dart:async';

import 'package:apparule/src/features/measurements/data/camera_service.dart';
import 'package:apparule/src/features/measurements/data/camera_service_live.dart';
import 'package:camera_platform_interface/camera_platform_interface.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

/// The plugin's native side, scripted: one session at a time like CameraX,
/// with every create, open and dispose written to [log].
class _FakeCameraPlatform extends CameraPlatform {
  final List<String> log = <String>[];
  final StreamController<CameraEvent> _events =
      StreamController<CameraEvent>.broadcast();
  int _next = 0;

  /// While set, opening waits on it (a hung native open).
  Completer<void>? hold;

  /// The microphone was declined: an open with sound fails.
  bool audioDenied = false;

  /// How many opens fail before one goes through (CameraX right after
  /// another camera closed).
  int failingOpens = 0;

  @override
  Future<int> createCameraWithSettings(
    CameraDescription cameraDescription,
    MediaSettings mediaSettings,
  ) async {
    if (audioDenied && mediaSettings.enableAudio) {
      throw CameraException('AudioAccessDenied', 'declined');
    }
    final id = ++_next;
    log.add(
      'create $id ${cameraDescription.name} '
      '${mediaSettings.enableAudio ? 'sound' : 'silent'}',
    );
    return id;
  }

  @override
  Future<void> initializeCamera(
    int cameraId, {
    ImageFormatGroup imageFormatGroup = ImageFormatGroup.unknown,
  }) async {
    final waiting = hold;
    if (waiting != null) await waiting.future;
    if (failingOpens > 0) {
      failingOpens--;
      log.add('fail $cameraId');
      throw CameraException('cameraError', 'busy');
    }
    log.add('open $cameraId');
    _events.add(
      CameraInitializedEvent(
        cameraId,
        1280,
        720,
        ExposureMode.auto,
        true,
        FocusMode.auto,
        true,
      ),
    );
  }

  @override
  Stream<CameraInitializedEvent> onCameraInitialized(int cameraId) => _events
      .stream
      .where((e) => e is CameraInitializedEvent && e.cameraId == cameraId)
      .cast<CameraInitializedEvent>();

  @override
  Stream<CameraErrorEvent> onCameraError(int cameraId) =>
      StreamController<CameraErrorEvent>.broadcast().stream;

  @override
  Stream<DeviceOrientationChangedEvent> onDeviceOrientationChanged() =>
      StreamController<DeviceOrientationChangedEvent>.broadcast().stream;

  @override
  Widget buildPreview(int cameraId) => Texture(textureId: cameraId);

  @override
  Future<void> dispose(int cameraId) async => log.add('dispose $cameraId');
}

const CameraDescription _back = CameraDescription(
  name: 'back',
  lensDirection: CameraLensDirection.back,
  sensorOrientation: 90,
);
const CameraDescription _front = CameraDescription(
  name: 'front',
  lensDirection: CameraLensDirection.front,
  sensorOrientation: 270,
);

/// The live camera's lifecycle and permission state machine: the Story,
/// Reel and measurement cameras share one service, so these hold for all
/// three on Android and iOS alike.
void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  late _FakeCameraPlatform platform;
  late CameraServiceLive service;

  setUp(() {
    binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    platform = _FakeCameraPlatform();
    CameraPlatform.instance = platform;
    service = CameraServiceLive(
      cameras: () async => const <CameraDescription>[_back, _front],
      startTimeout: const Duration(milliseconds: 300),
      listWaits: const <Duration>[Duration(milliseconds: 10)],
      retryWait: const Duration(milliseconds: 10),
    );
  });

  Future<void> settle([int ms = 20]) =>
      Future<void>.delayed(Duration(milliseconds: ms));

  Future<void> lifecycle(List<AppLifecycleState> states) async {
    states.forEach(binding.handleAppLifecycleStateChanged);
    await settle();
  }

  const toBackground = <AppLifecycleState>[
    AppLifecycleState.inactive,
    AppLifecycleState.hidden,
    AppLifecycleState.paused,
  ];
  const toFront = <AppLifecycleState>[
    AppLifecycleState.hidden,
    AppLifecycleState.inactive,
    AppLifecycleState.resumed,
  ];

  tearDown(() async {
    await service.release();
  });

  test('the microphone prompt over the camera never closes it: the '
      'open finishes once, after the prompt', () async {
    platform.hold = Completer<void>();
    final opening = service.initialize(audio: true);
    await settle();
    // The system prompt: the app is inactive, then in front again.
    await lifecycle(const <AppLifecycleState>[
      AppLifecycleState.inactive,
    ]);
    await settle(600);
    await lifecycle(const <AppLifecycleState>[
      AppLifecycleState.resumed,
    ]);
    platform.hold!.complete();
    await opening;
    expect(service.isReady, isTrue);
    expect(platform.log, <String>['create 1 front sound', 'open 1']);
  });

  test('the background closes the camera and the front opens it again '
      'on the same lens with the same sound', () async {
    await service.initialize(audio: true, facing: CameraFacing.back);
    expect(service.isReady, isTrue);

    await lifecycle(toBackground);
    expect(service.isReady, isFalse);
    expect(platform.log.last, 'dispose 1');

    await lifecycle(toFront);
    await settle();
    expect(service.isReady, isTrue);
    expect(service.facing, CameraFacing.back);
    expect(platform.log, <String>[
      'create 1 back sound',
      'open 1',
      'dispose 1',
      'create 2 back sound',
      'open 2',
    ]);
  });

  testWidgets('the preview follows the live camera when it is opened again', (
    tester,
  ) async {
    await tester.runAsync(() => service.initialize());
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: service.buildPreview(),
      ),
    );
    expect(tester.widget<Texture>(find.byType(Texture)).textureId, 1);

    // A new controller (the other lens, or the same one back from the
    // background) shows without the screen rebuilding.
    await tester.runAsync(service.flip);
    await tester.pump();
    expect(tester.widget<Texture>(find.byType(Texture)).textureId, 2);
    await tester.runAsync(service.release);
  });

  test('a released camera stays closed in the front', () async {
    await service.initialize();
    await service.release();
    await lifecycle(toBackground);
    await lifecycle(toFront);
    await settle();
    expect(service.isReady, isFalse);
    expect(platform.log, <String>[
      'create 1 front silent',
      'open 1',
      'dispose 1',
    ]);
  });

  test('a screen replaced by another (Story to Reel) releases before '
      'the next one opens', () async {
    await service.initialize();
    // The Story screen's dispose does not await its release.
    unawaited(service.release());
    await service.initialize(audio: true);
    expect(service.isReady, isTrue);
    expect(platform.log, <String>[
      'create 1 front silent',
      'open 1',
      'dispose 1',
      'create 2 front sound',
      'open 2',
    ]);
  });

  test('a screen that asks before the one it replaces lets go (the Reel '
      'route built before the Story route is gone) keeps the camera, with '
      'its sound', () async {
    final story = Object();
    final reel = Object();
    await service.initialize(owner: story);
    await service.initialize(audio: true, owner: reel);
    await service.release(owner: story);
    await settle();
    expect(service.isReady, isTrue);
    expect(platform.log, <String>[
      'create 1 front silent',
      'open 1',
      'dispose 1',
      'create 2 front sound',
      'open 2',
    ]);
    // Try Again asks twice with no release between: still one camera.
    await service.initialize(audio: true, owner: reel);
    expect(platform.log, hasLength(5));
  });

  test('a camera list that comes back empty right after a close is read '
      'again before the screen hears of it', () async {
    var reads = 0;
    service = CameraServiceLive(
      cameras: () async => ++reads == 1
          ? const <CameraDescription>[]
          : const <CameraDescription>[_back, _front],
      listWaits: const <Duration>[Duration(milliseconds: 10)],
    );
    await service.initialize(audio: true);
    expect(service.isReady, isTrue);
    expect(reads, 2);
  });

  test('a failed open is tried once more, the failed controller disposed '
      'first; a second failure reaches the screen', () async {
    platform.failingOpens = 1;
    await service.initialize(audio: true);
    expect(service.isReady, isTrue);
    expect(platform.log, <String>[
      'create 1 front sound',
      'fail 1',
      'dispose 1',
      'create 2 front sound',
      'open 2',
    ]);

    await service.release();
    platform
      ..log.clear()
      ..failingOpens = 2;
    await expectLater(service.initialize(), throwsA(isA<CameraException>()));
    expect(service.isReady, isFalse);
  });

  test('an open that hangs fails after the timeout in front; time '
      'behind a prompt does not count', () async {
    platform.hold = Completer<void>();
    Object? error;
    unawaited(
      service.initialize(audio: true).catchError((Object e) => error = e),
    );
    await settle();
    await lifecycle(const <AppLifecycleState>[
      AppLifecycleState.inactive,
    ]);
    await settle(900);
    expect(error, isNull);

    await lifecycle(const <AppLifecycleState>[
      AppLifecycleState.resumed,
    ]);
    await settle(500);
    expect(error, isA<CameraStartTimeoutException>());
    expect(service.isReady, isFalse);

    // Try Again opens a new camera; the stuck one is closed once it
    // settles and the new one opened again.
    final stuck = platform.hold!;
    platform.hold = null;
    await service.initialize(audio: true);
    expect(service.isReady, isTrue);
    stuck.complete();
    await settle();
    await settle();
    expect(service.isReady, isTrue);
    expect(platform.log, <String>[
      'create 1 front sound',
      'create 2 front sound',
      'open 2',
      'open 1',
      'dispose 1',
      'dispose 2',
      'create 3 front sound',
      'open 3',
    ]);
  });

  test('a declined microphone costs the sound, never the camera', () async {
    platform.audioDenied = true;
    await service.initialize(audio: true);
    expect(service.isReady, isTrue);
    expect(
      platform.log.where((e) => e != 'dispose -1'),
      <String>['create 1 front silent', 'open 1'],
    );
  });
}
