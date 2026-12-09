import 'dart:async';

import 'package:apparule/src/core/data/not_found.dart' show isNotFound;
import 'package:apparule/src/features/body/data/body_repository.dart';
import 'package:apparule/src/features/body/domain/body_profile.dart';
import 'package:apparule/src/features/tryon/data/try_on_repository.dart';
import 'package:apparule/src/features/tryon/domain/try_on_look.dart';
import 'package:apparule/src/features/tryon/domain/try_on_options.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart' show Provider;
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'try_on_view_model.g.dart';

/// Where Try On stands for one post.
enum TryOnPhase {
  /// Reading the look.
  loading,

  /// The shopper has no measurements: on to the Measure flow.
  noMeasurements,

  /// The garment is being fitted to the shopper's body.
  fitting,

  /// The fitted 3D body and garment are ready to turn and recolour.
  ready,

  /// The post has no ready 3D garment (or the fit found none): a plain
  /// message, and the order still open.
  notReady,

  /// The look or the fit could not be read; Try Again reads it again.
  failed,
}

/// Why [TryOnPhase.failed] was reached.
enum TryOnFailure { load, timeout }

/// How often the fit is asked again while it is processing, and how long
/// before it is given up.
@immutable
class TryOnPolling {
  const TryOnPolling({
    this.every = const Duration(seconds: 3),
    this.timeout = const Duration(seconds: 90),
  });

  final Duration every;
  final Duration timeout;
}

/// Overridden in tests to poll without waiting.
final Provider<TryOnPolling> tryOnPollingProvider = Provider<TryOnPolling>(
  (ref) => const TryOnPolling(),
);

@immutable
class TryOnState {
  const TryOnState({
    this.phase = TryOnPhase.loading,
    this.look,
    this.options,
    this.glbUrl,
    this.body,
    this.readouts = const <TryOnReadout>[],
    this.fabricId,
    this.colourId,
    this.failure,
  });

  final TryOnPhase phase;
  final TryOnLook? look;
  final TryOnOptions? options;

  /// The glb of the shopper's body in the garment; set once [phase] is ready.
  final String? glbUrl;
  final BodyProfile? body;
  final List<TryOnReadout> readouts;

  /// The fabric the shopper chose, null while none is (the garment's own
  /// material shows).
  final String? fabricId;

  /// The colour the shopper chose; Original while it is the garment's own.
  final String? colourId;
  final TryOnFailure? failure;

  TryOnState copyWith({
    TryOnPhase? phase,
    TryOnLook? look,
    TryOnOptions? options,
    String? glbUrl,
    BodyProfile? body,
    List<TryOnReadout>? readouts,
    String? fabricId,
    String? colourId,
    TryOnFailure? failure,
  }) => TryOnState(
    phase: phase ?? this.phase,
    look: look ?? this.look,
    options: options ?? this.options,
    glbUrl: glbUrl ?? this.glbUrl,
    body: body ?? this.body,
    readouts: readouts ?? this.readouts,
    fabricId: fabricId ?? this.fabricId,
    colourId: colourId ?? this.colourId,
    failure: failure ?? this.failure,
  );

  TryOnFabricOption? get fabric => options?.fabric(fabricId);

  TryOnColourOption? get colour => options?.colour(colourId);
}

/// Try On's ViewModel for one post: reads the look, asks for the garment to
/// be fitted to the shopper's own 3D body (polling while it processes), and
/// holds the fabric and colour the shopper picks. A garment's bust or chest
/// point reads the body's own torso measure.
@riverpod
class TryOnViewModel extends _$TryOnViewModel {
  bool _disposed = false;

  @override
  TryOnState build(String postId) {
    _disposed = false;
    ref.onDispose(() => _disposed = true);
    unawaited(Future<void>.microtask(_load));
    return const TryOnState();
  }

  /// Reads everything again.
  void reload() {
    state = const TryOnState();
    unawaited(_load());
  }

  void chooseFabric(String id) => state = state.copyWith(fabricId: id);

  void chooseColour(String id) => state = state.copyWith(colourId: id);

  Future<void> _load() async {
    try {
      final look = await ref.read(tryOnRepositoryProvider).look(postId);
      if (_disposed) return;
      final options = TryOnOptions.of(look);
      final saved = TryOnState(
        look: look,
        options: options,
        fabricId: options.fabric(look.savedFabricId)?.id,
        colourId:
            options.colour(look.savedColourId)?.id ?? options.colours.first.id,
      );
      if (!look.isTryable) {
        state = saved.copyWith(phase: TryOnPhase.notReady);
        return;
      }
      final body = await ref.read(bodyRepositoryProvider).currentBody();
      if (_disposed) return;
      if (body == null) {
        state = saved.copyWith(phase: TryOnPhase.noMeasurements);
        return;
      }
      state = saved.copyWith(
        body: body,
        readouts: _readouts(look, body),
        phase: TryOnPhase.fitting,
      );
      await _fit();
    } on Object {
      if (_disposed) return;
      state = state.copyWith(
        phase: TryOnPhase.failed,
        failure: TryOnFailure.load,
      );
    }
  }

  Future<void> _fit() async {
    final polling = ref.read(tryOnPollingProvider);
    final repository = ref.read(tryOnRepositoryProvider);
    // Asks again every [TryOnPolling.every] until [TryOnPolling.timeout] has
    // been spent waiting.
    final asks = polling.every.inMicroseconds == 0
        ? 1
        : (polling.timeout.inMicroseconds / polling.every.inMicroseconds)
              .ceil();
    for (var ask = 1; ; ask++) {
      final TryOnFit fit;
      try {
        fit = await repository.fit(postId);
      } on Object catch (error) {
        if (_disposed) return;
        if (error is NoMeasurementsError) {
          state = state.copyWith(phase: TryOnPhase.noMeasurements);
        } else if (isNotFound(error)) {
          state = state.copyWith(phase: TryOnPhase.notReady);
        } else {
          state = state.copyWith(
            phase: TryOnPhase.failed,
            failure: TryOnFailure.load,
          );
        }
        return;
      }
      if (_disposed) return;
      if (!fit.processing) {
        state = state.copyWith(phase: TryOnPhase.ready, glbUrl: fit.glbUrl);
        return;
      }
      if (ask >= asks) {
        state = state.copyWith(
          phase: TryOnPhase.failed,
          failure: TryOnFailure.timeout,
        );
        return;
      }
      await Future<void>.delayed(polling.every);
      if (_disposed) return;
    }
  }

  static List<TryOnReadout> _readouts(TryOnLook look, BodyProfile body) {
    final readouts = <TryOnReadout>[];
    for (final point in look.fitPoints) {
      final region = _bodyRegion(point.region, body);
      final cm = body.measurementAt(region);
      if (cm == null) continue;
      readouts.add(
        TryOnReadout(
          region: region,
          bodyCm: cm,
          fit: fitFor(cm, point.garmentMaxCm),
        ),
      );
    }
    return readouts;
  }
}

/// A bust point on a chest body reads the chest, and the other way round.
BodyRegion _bodyRegion(BodyRegion region, BodyProfile body) =>
    (region == BodyRegion.bust || region == BodyRegion.chest)
    ? body.torsoRegion
    : region;
