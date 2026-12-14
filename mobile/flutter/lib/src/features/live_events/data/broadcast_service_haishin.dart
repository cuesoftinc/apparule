import 'dart:async';

import 'package:apparule/src/features/live_events/data/broadcast_service.dart';
import 'package:apparule/src/features/measurements/data/camera_service_live.dart'
    show cameraAccessDenied, waitForCameras;
import 'package:camera/camera.dart';
import 'package:flutter/widgets.dart';
import 'package:haishin_kit/haishin_kit.dart';

/// The real broadcaster: HaishinKit captures the camera and microphone and
/// publishes them over RTMP. The camera plugin asks for access first, since
/// HaishinKit does not, and a placeholder session carries the preview until
/// [start] opens the real one against the host's ingest address.
class BroadcastServiceHaishin implements BroadcastService {
  static const String _previewUrl = 'rtmp://localhost/live/preview';
  static const int _width = 720;
  static const int _height = 1280;
  static const int _retries = 5;

  final StreamController<BroadcastState> _states =
      StreamController<BroadcastState>.broadcast();
  MediaMixer? _mixer;
  StreamSession? _preview;
  StreamSession? _session;
  StreamSubscription<StreamSessionReadyState>? _watch;
  List<VideoSource> _sources = <VideoSource>[];
  VideoSource? _current;
  bool _wantLive = false;
  int _attempts = 0;
  String? _url;

  @override
  Future<void> prepare() async {
    if (_mixer != null) return;
    await _askAccess();
    _sources = await HaishinKitPlatformInterface.instance.videoSources;
    if (_sources.isEmpty) throw const BroadcastPermissionDeniedException();
    _current = _sources.firstWhere(
      (s) => s.position == CameraPosition.back,
      orElse: () => _sources.first,
    );
    final mixer = await MediaMixer.create();
    await mixer.attachAudio(0, AudioSource());
    await mixer.attachVideo(0, _current);
    mixer.screen?.size = const ScreenObjectSize(width: _width, height: _height);
    await mixer.startRunning();
    _mixer = mixer;
    _preview = await StreamSession.create(
      _previewUrl,
      StreamSessionMode.publish,
    );
  }

  /// Asks for camera access through the camera plugin. The list is read
  /// again while another camera is still closing, and a probe that fails for
  /// any reason but a refusal is tried once more before the screen hears.
  Future<void> _askAccess() async {
    for (var attempt = 0; ; attempt++) {
      try {
        final cameras = await waitForCameras(availableCameras);
        final probe = CameraController(cameras.first, ResolutionPreset.low);
        try {
          await probe.initialize();
        } finally {
          await probe.dispose();
        }
        return;
      } on CameraException catch (error) {
        if (cameraAccessDenied(error) || attempt > 0) {
          throw const BroadcastPermissionDeniedException();
        }
        await Future<void>.delayed(const Duration(milliseconds: 400));
      }
    }
  }

  @override
  Widget buildPreview() => _preview == null
      ? const SizedBox.expand()
      : StreamSessionView(
          _preview,
          key: ValueKey<int?>(_preview!.memory),
          videoGravity: VideoGravity.resizeAspectFill,
        );

  @override
  Future<void> start(String url) async {
    _url = url;
    _wantLive = true;
    _attempts = 0;
    await _connect();
  }

  Future<void> _connect() async {
    final url = _url;
    if (url == null) return;
    _states.add(
      _attempts == 0 ? BroadcastState.connecting : BroadcastState.reconnecting,
    );
    await _closeSession();
    try {
      final session = await StreamSession.create(
        url,
        StreamSessionMode.publish,
      );
      _session = session;
      await session.setVideoSize(width: _width, height: _height);
      _watch = session.readyState.listen(_onState);
      await session.connect();
    } on Object {
      await _retry();
    }
  }

  void _onState(StreamSessionReadyState state) {
    switch (state) {
      case StreamSessionReadyState.open:
        _attempts = 0;
        _states.add(BroadcastState.live);
      case StreamSessionReadyState.closed:
        if (_wantLive) unawaited(_retry());
      case StreamSessionReadyState.connecting:
      case StreamSessionReadyState.closing:
        break;
    }
  }

  Future<void> _retry() async {
    if (!_wantLive) return;
    if (_attempts >= _retries) {
      _states.add(BroadcastState.failed);
      return;
    }
    _attempts++;
    _states.add(BroadcastState.reconnecting);
    await Future<void>.delayed(Duration(seconds: _attempts));
    if (_wantLive) await _connect();
  }

  Future<void> _closeSession() async {
    await _watch?.cancel();
    _watch = null;
    final session = _session;
    _session = null;
    if (session == null) return;
    try {
      await session.close();
      await session.dispose();
    } on Object {
      // The link was already gone.
    }
  }

  @override
  Future<void> stop() async {
    _wantLive = false;
    await _closeSession();
    _states.add(BroadcastState.idle);
  }

  @override
  Future<void> setMicrophone({required bool on}) async {
    await _mixer?.attachAudio(0, on ? AudioSource() : null);
  }

  @override
  Future<void> setCamera({required bool on}) async {
    await _mixer?.attachVideo(0, on ? _current : null);
  }

  @override
  Future<void> flip() async {
    final now = _current;
    if (now == null || _sources.length < 2) return;
    final wanted = now.position == CameraPosition.back
        ? CameraPosition.front
        : CameraPosition.back;
    final next = _sources.firstWhere(
      (s) => s.position == wanted,
      orElse: () => now,
    );
    _current = next;
    await _mixer?.attachVideo(0, next);
  }

  @override
  Stream<BroadcastState> get state => _states.stream;

  @override
  Future<void> release() async {
    _wantLive = false;
    await _closeSession();
    final preview = _preview;
    _preview = null;
    try {
      await preview?.dispose();
    } on Object {
      // Already released.
    }
    final mixer = _mixer;
    _mixer = null;
    try {
      await mixer?.stopRunning();
      await mixer?.dispose();
    } on Object {
      // Already released.
    }
  }
}
