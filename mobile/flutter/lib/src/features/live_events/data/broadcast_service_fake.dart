import 'dart:async';

import 'package:apparule/src/features/live_events/data/broadcast_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// The TEST_MODE broadcaster: previews the bundled sample frame and walks
/// idle, connecting and live on [start].
class BroadcastServiceFake implements BroadcastService {
  BroadcastServiceFake({
    this.permissionDenied = false,
    this.connectDelay = Duration.zero,
    AssetBundle? bundle,
  }) : _bundle = bundle ?? rootBundle;

  static const String _asset = 'assets/seed/dev/sample_frontal.png';

  final bool permissionDenied;
  final Duration connectDelay;
  final AssetBundle _bundle;
  final StreamController<BroadcastState> _states =
      StreamController<BroadcastState>.broadcast();

  /// What the screens asked of the encoder, in order, for tests.
  final List<String> calls = <String>[];

  /// Reports a state as if the link had changed, for tests.
  void emit(BroadcastState value) => _states.add(value);

  @override
  Future<void> prepare() async {
    calls.add('prepare');
    if (permissionDenied) throw const BroadcastPermissionDeniedException();
  }

  @override
  Widget buildPreview() =>
      Image.asset(_asset, bundle: _bundle, fit: BoxFit.cover);

  @override
  Future<void> start(String url) async {
    calls.add('start $url');
    _states.add(BroadcastState.connecting);
    if (connectDelay > Duration.zero) await Future<void>.delayed(connectDelay);
    _states.add(BroadcastState.live);
  }

  @override
  Future<void> stop() async {
    calls.add('stop');
    _states.add(BroadcastState.idle);
  }

  @override
  Future<void> setMicrophone({required bool on}) async =>
      calls.add('microphone $on');

  @override
  Future<void> setCamera({required bool on}) async => calls.add('camera $on');

  @override
  Future<void> flip() async => calls.add('flip');

  @override
  Stream<BroadcastState> get state => _states.stream;

  @override
  Future<void> release() async {
    calls.add('release');
  }
}
