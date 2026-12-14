import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Starts the upload gate ahead of an upload (`POST /media/warm`). The safety
/// check scales to zero and a cold start takes one to two minutes, so the
/// composer, the cameras and Measure call [warm] when they open: by the time
/// the person sends, the gate is usually up. Never waits and never fails; at
/// most one call goes out a minute.
class UploadGateWarmer {
  UploadGateWarmer(this._dio, {DateTime Function()? now})
    : _now = now ?? DateTime.now;

  /// No API behind the app (the fakes): nothing to start.
  UploadGateWarmer.none() : _dio = null, _now = DateTime.now;

  final Dio? _dio;
  final DateTime Function() _now;
  DateTime? _last;

  static const Duration _every = Duration(minutes: 1);

  void warm() {
    final dio = _dio;
    if (dio == null) return;
    final now = _now();
    if (_last != null && now.difference(_last!) < _every) return;
    _last = now;
    unawaited(
      dio
          .post<void>('/api/v1/media/warm')
          .then<void>((_) {}, onError: (Object _) {}),
    );
  }
}

/// Overridden with the API's warmer by the entrypoints that talk to it
/// (di.dart); the fakes keep the no-op.
final uploadGateWarmerProvider = Provider<UploadGateWarmer>(
  (ref) => UploadGateWarmer.none(),
);
