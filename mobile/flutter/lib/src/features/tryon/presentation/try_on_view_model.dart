import 'dart:async';

import 'package:apparule/src/core/data/api_errors.dart'
    show ApiFailure, isRateLimited;
import 'package:apparule/src/core/data/not_found.dart' show isNotFound;
import 'package:apparule/src/features/body/data/body_repository.dart';
import 'package:apparule/src/features/body/domain/body_profile.dart';
import 'package:apparule/src/features/tryon/data/try_on_photo_cache.dart';
import 'package:apparule/src/features/tryon/data/try_on_repository.dart';
import 'package:apparule/src/features/tryon/domain/render_limit.dart';
import 'package:apparule/src/features/tryon/domain/try_on_look.dart';
import 'package:apparule/src/features/tryon/domain/try_on_options.dart';
import 'package:apparule/src/features/tryon/domain/try_on_render.dart';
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

/// The two views of Try On: the photo-realistic picture, and the 3D body.
enum TryOnTab { photo, threeD }

/// The phase of a render the server holds as failed: unavailable when the
/// provider is out of credits, otherwise failed.
TryOnPhotoPhase photoPhaseOfFailure(TryOnRender render) =>
    render.providerUnavailable
    ? TryOnPhotoPhase.unavailable
    : TryOnPhotoPhase.failed;

/// Where the photo-realistic picture stands.
enum TryOnPhotoPhase {
  /// Being made (the previous picture, if any, stays dimmed under it).
  rendering,

  /// The shopper has to say whether their photo may go to the try-on
  /// provider. Nothing is being made: the picture waits for the answer.
  consentNeeded,

  /// The person said Not Now (this session or before, as the server keeps
  /// it): nothing is made from their photo, and the consent is offered again
  /// only from the Photo view's own button, never on its own.
  declined,

  /// The Measure portrait was asked for before the account chose its body:
  /// the app asks Woman or Man first (the clothing follows the body).
  bodyChoiceNeeded,

  /// The picture is ready.
  ready,

  /// It could not be made; Try Again asks again.
  failed,

  /// The server asked the app to slow down.
  rateLimited,

  /// The picture provider is out of credits: Photo Try On is off for now.
  /// Try Again asks again once credits are added.
  unavailable,

  /// Measurements are saved but no body look is chosen: the Photo tab sends
  /// the shopper to choose it.
  needsLook,

  /// No photo and no measurements: the Photo tab sends the shopper to add
  /// them.
  needsPerson,

  /// Not offered: switched off, or the shopper's photo
  /// was declined and the server has no body picture to give instead. Try On
  /// is the 3D view alone.
  off,

  /// The shopper deleted their pictures of this look.
  removed,
}

/// How often the fit and the picture are asked again while they are being
/// made, how long before each is given up, and how long a fabric or colour
/// choice rests before the picture is asked for again. The picture waits past
/// the worker's own 300 s limit plus a cold start: a first look on a drawn
/// body is photographed as a real person first and takes 3 to 5 minutes.
@immutable
class TryOnPolling {
  const TryOnPolling({
    this.every = const Duration(seconds: 3),
    this.timeout = const Duration(seconds: 240),
    this.renderTimeout = const Duration(seconds: 360),
    this.renderDebounce = const Duration(milliseconds: 600),
  });

  final Duration every;
  final Duration timeout;
  final Duration renderTimeout;
  final Duration renderDebounce;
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
    this.tab = TryOnTab.photo,
    this.photo = TryOnPhotoPhase.rendering,
    this.renderLimit,
    this.photoUrl,
    this.personKind,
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

  /// The view the shopper is on; Photo until they ask for 3D.
  final TryOnTab tab;

  /// The picture's own state, apart from the 3D fit's [phase].
  final TryOnPhotoPhase photo;

  /// Which limit refused the picture and when it lifts, while [photo] is
  /// [TryOnPhotoPhase.rateLimited].
  final RenderLimit? renderLimit;

  /// The signed URL of the picture shown (the previous one while a new one
  /// is made); held in memory only.
  final String? photoUrl;
  final TryOnPersonKind? personKind;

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
    TryOnTab? tab,
    TryOnPhotoPhase? photo,
    RenderLimit? renderLimit,
    String? photoUrl,
    TryOnPersonKind? personKind,
    bool clearPhoto = false,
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
    tab: tab ?? this.tab,
    photo: photo ?? this.photo,
    renderLimit: photo == null ? renderLimit ?? this.renderLimit : renderLimit,
    photoUrl: clearPhoto ? null : photoUrl ?? this.photoUrl,
    personKind: clearPhoto ? null : personKind ?? this.personKind,
  );

  /// Whether the picture is offered at all, so the page has its Photo and 3D
  /// views.
  bool get photoOn =>
      (look?.isTryable ?? false) && photo != TryOnPhotoPhase.off;

  /// The view drawn: the 3D view alone when the picture is not offered.
  TryOnTab get shownTab => photoOn ? tab : TryOnTab.threeD;

  TryOnFabricOption? get fabric => options?.fabric(fabricId);

  TryOnColourOption? get colour => options?.colour(colourId);
}

/// Try On's ViewModel for one post: reads the look, asks for the
/// photo-realistic picture of the shopper in it (polling while it is made)
/// and for the garment to be fitted to the shopper's own 3D body (polling
/// while it processes), and holds the fabric and colour the shopper picks. A
/// garment's bust or chest point reads the body's own torso measure.
@riverpod
class TryOnViewModel extends _$TryOnViewModel {
  bool _disposed = false;
  Timer? _debounce;

  /// Counts the picture requests: one that is no longer the latest stops.
  int _photoSeq = 0;

  /// Counts the fit loops: one that is no longer the latest stops.
  int _fitSeq = 0;

  /// The fabric and colour the latest picture request was made for.
  String? _requestedKey;

  /// The shopper said Not Now, so the picture asks for no more consent.
  bool _consentDeclined = false;

  @override
  TryOnState build(String postId) {
    _disposed = false;
    ref.onDispose(() {
      _disposed = true;
      _debounce?.cancel();
    });
    unawaited(Future<void>.microtask(_load));
    return const TryOnState();
  }

  /// Reads everything again.
  void reload() {
    _debounce?.cancel();
    _photoSeq++;
    _fitSeq++;
    _requestedKey = null;
    // The shopper stays on the view they were on (a failed 3D fit retries
    // on the 3D tab).
    state = TryOnState(tab: state.tab);
    unawaited(_load());
  }

  void chooseFabric(String id) {
    state = state.copyWith(fabricId: id);
    _variantChanged();
  }

  void chooseColour(String id) {
    state = state.copyWith(colourId: id);
    _variantChanged();
  }

  /// Photo or 3D. Coming back to Photo asks for the picture of a choice made
  /// meanwhile, or of one that was deleted.
  void selectTab(TryOnTab tab) {
    state = state.copyWith(tab: tab);
    // Coming to 3D while the fit is still being made asks for it at once, so
    // a fit stored meanwhile shows without waiting for the next poll.
    if (tab == TryOnTab.threeD && state.phase == TryOnPhase.fitting) {
      unawaited(_fit());
    }
    if (tab == TryOnTab.photo && state.photoOn && _photoStale) {
      unawaited(_requestPhoto());
    }
  }

  /// Asks for the picture again after a failure or a rate limit.
  void retryPhoto() => unawaited(_requestPhoto());

  /// The picture on screen did not load (its signed URL may have expired):
  /// it is forgotten and Try Again asks for it afresh.
  void photoImageFailed() {
    if (state.photo != TryOnPhotoPhase.ready) return;
    ref.read(tryOnPhotoCacheProvider).forget(postId);
    _requestedKey = null;
    state = state.copyWith(photo: TryOnPhotoPhase.failed, clearPhoto: true);
  }

  /// The shopper allowed their photo to go to the try-on provider.
  Future<void> allowPhoto() async {
    state = state.copyWith(photo: TryOnPhotoPhase.rendering);
    try {
      await ref.read(tryOnRepositoryProvider).setPhotoConsent(allowed: true);
    } on Object {
      if (_disposed) return;
      state = state.copyWith(photo: TryOnPhotoPhase.failed);
      return;
    }
    if (_disposed) return;
    _consentDeclined = false;
    await _requestPhoto();
  }

  /// Not Now: the picture is asked for again, and the server answers with
  /// the render of the shopper's body, or Try On is the 3D view alone.
  Future<void> declinePhoto() async {
    _consentDeclined = true;
    state = state.copyWith(photo: TryOnPhotoPhase.rendering);
    try {
      await ref.read(tryOnRepositoryProvider).setPhotoConsent(allowed: false);
    } on Object {
      // The answer only spares the next visit the question.
    }
    if (_disposed) return;
    await _requestPhoto();
  }

  /// Removes the shopper's pictures of this look; throws when the server
  /// could not, leaving the picture as it was.
  Future<void> deletePicture() async {
    await ref.read(tryOnRepositoryProvider).deleteRender(postId);
    if (_disposed) return;
    _debounce?.cancel();
    _photoSeq++;
    _requestedKey = null;
    ref.read(tryOnPhotoCacheProvider).forget(postId);
    state = state.copyWith(
      photo: TryOnPhotoPhase.removed,
      tab: TryOnTab.threeD,
      clearPhoto: true,
    );
  }

  String? get _fabricForRender =>
      (state.fabric?.isAsPictured ?? true) ? null : state.fabric?.id;

  String? get _colourForRender =>
      (state.colour?.isOriginal ?? true) ? null : state.colour?.id;

  String get _variantKey => '$_fabricForRender|$_colourForRender';

  /// The picture on screen is not the one the current choice asks for.
  bool get _photoStale =>
      state.photo == TryOnPhotoPhase.removed || _requestedKey != _variantKey;

  void _variantChanged() {
    if (!state.photoOn || state.tab != TryOnTab.photo) return;
    _debounce?.cancel();
    _debounce = Timer(
      ref.read(tryOnPollingProvider).renderDebounce,
      () => unawaited(_requestPhoto()),
    );
  }

  Future<void> _load() async {
    try {
      final look = await ref.read(tryOnRepositoryProvider).look(postId);
      if (_disposed) return;
      final options = TryOnOptions.of(look);
      final previous = look.render;
      final saved = TryOnState(
        // The view the shopper is on (reload keeps it) is the view shown.
        tab: state.tab,
        look: look,
        options: options,
        fabricId:
            options.fabric(look.savedFabricId)?.id ??
            TryOnFabricOption.asPicturedId,
        colourId:
            options.colour(look.savedColourId)?.id ?? options.colours.first.id,
        photo: (previous?.ready ?? false)
            ? TryOnPhotoPhase.ready
            : TryOnPhotoPhase.rendering,
        photoUrl: previous?.imageUrl,
        personKind: previous?.personKind,
      );
      if (!look.isTryable) {
        state = saved.copyWith(
          phase: TryOnPhase.notReady,
          photo: TryOnPhotoPhase.off,
          tab: TryOnTab.threeD,
        );
        return;
      }
      // The fit is asked for at once, while the body is read (or built, on a
      // first try-on): the server makes the two side by side, and watches the
      // fit, so a shopper who leaves is told when it is ready.
      state = saved.copyWith(phase: TryOnPhase.fitting);
      unawaited(_requestPhoto(initial: true));
      final fitting = _fit();
      final fitSeq = _fitSeq;
      final BodyProfile? body;
      try {
        body = await ref.read(bodyRepositoryProvider).currentBody();
      } on Object {
        if (fitSeq == _fitSeq) _fitSeq++;
        rethrow;
      }
      if (_disposed) return;
      if (body == null) {
        if (fitSeq == _fitSeq) _fitSeq++;
        state = state.copyWith(phase: TryOnPhase.noMeasurements);
        return;
      }
      state = state.copyWith(body: body, readouts: _readouts(look, body));
      await fitting;
    } on Object {
      if (_disposed) return;
      state = state.copyWith(
        phase: TryOnPhase.failed,
        failure: TryOnFailure.load,
      );
    }
  }

  void _photoOff() =>
      state = state.copyWith(photo: TryOnPhotoPhase.off, tab: TryOnTab.threeD);

  /// Asks for the picture of the current fabric and colour, and asks again
  /// every [TryOnPolling.every] while it is being made, up to
  /// [TryOnPolling.renderTimeout]. A picture already on screen (the one the
  /// look carried, or one cached for this choice) stays undimmed until the
  /// server says the new one is still being made. Before asking again it reads
  /// whether the render failed: asking after a failure would queue a new one,
  /// so a failure shows Try Again.
  Future<void> _requestPhoto({bool initial = false}) async {
    _debounce?.cancel();
    final look = state.look;
    if (look == null || !look.isTryable) return;
    final seq = ++_photoSeq;
    final fabric = _fabricForRender;
    final colour = _colourForRender;
    _requestedKey = _variantKey;
    final cache = ref.read(tryOnPhotoCacheProvider);
    final cached = cache.read(postId, fabric, colour);
    final silent =
        cached != null ||
        (initial &&
            state.photo == TryOnPhotoPhase.ready &&
            state.photoUrl != null);
    if (cached != null) {
      state = state.copyWith(
        photo: TryOnPhotoPhase.ready,
        photoUrl: cached.imageUrl,
        personKind: cached.personKind,
      );
    } else if (!silent) {
      state = state.copyWith(photo: TryOnPhotoPhase.rendering);
    }
    final polling = ref.read(tryOnPollingProvider);
    final asks = polling.every.inMicroseconds == 0
        ? 1
        : (polling.renderTimeout.inMicroseconds / polling.every.inMicroseconds)
              .ceil();
    final repository = ref.read(tryOnRepositoryProvider);
    var consentChecked = false;
    var ask = 1;
    while (true) {
      if (ask > 1) {
        final failed = await _failedOnServer(repository);
        if (_disposed || seq != _photoSeq) return;
        if (failed != null) {
          state = state.copyWith(photo: photoPhaseOfFailure(failed));
          return;
        }
      }
      final TryOnRender result;
      try {
        result = await repository.render(
          postId,
          fabricId: fabric,
          colourId: colour,
        );
      } on Object catch (error) {
        if (_disposed || seq != _photoSeq) return;
        if (error is ConsentRequiredError) {
          var stored = PhotoConsent.unasked;
          if (!consentChecked) {
            // Once only: the stored answer may already be yes, or a Not Now
            // from an earlier visit that is not asked again.
            consentChecked = true;
            try {
              stored = await repository.photoConsent();
            } on Object {
              stored = PhotoConsent.unasked;
            }
            if (_disposed || seq != _photoSeq) return;
            if (stored == PhotoConsent.allowed) continue;
          }
          if (_consentDeclined || stored == PhotoConsent.declined) {
            _photoOff();
          } else {
            state = state.copyWith(photo: TryOnPhotoPhase.consentNeeded);
          }
        } else if (error is NoPersonError) {
          state = state.copyWith(
            photo: error.next == NoPersonError.chooseLook
                ? TryOnPhotoPhase.needsLook
                : TryOnPhotoPhase.needsPerson,
          );
        } else if (error is RenderUnavailableError || isNotFound(error)) {
          _photoOff();
        } else if (!silent) {
          state = state.copyWith(
            photo: isRateLimited(error)
                ? TryOnPhotoPhase.rateLimited
                : TryOnPhotoPhase.failed,
            renderLimit: isRateLimited(error) ? RenderLimit.of(error) : null,
          );
        }
        return;
      }
      if (_disposed || seq != _photoSeq) return;
      if (result.failed) {
        state = state.copyWith(photo: photoPhaseOfFailure(result));
        return;
      }
      if (result.ready) {
        cache.write(postId, fabric, colour, result);
        state = state.copyWith(
          photo: TryOnPhotoPhase.ready,
          photoUrl: result.imageUrl,
          personKind: result.personKind,
        );
        return;
      }
      if (state.photo != TryOnPhotoPhase.rendering) {
        state = state.copyWith(photo: TryOnPhotoPhase.rendering);
      }
      if (ask >= asks) {
        state = state.copyWith(photo: TryOnPhotoPhase.failed);
        return;
      }
      ask++;
      await Future<void>.delayed(polling.every);
      if (_disposed || seq != _photoSeq) return;
    }
  }

  /// The look's render when the server holds this look's picture as failed
  /// (a read); a read that does not answer is not taken for a failure.
  Future<TryOnRender?> _failedOnServer(TryOnRepository repository) async {
    try {
      final render = (await repository.look(postId)).render;
      return render != null && render.failed ? render : null;
    } on Object {
      return null;
    }
  }

  /// Fits the garment to the shopper's body and asks again, with a gentle
  /// backoff (every, then up to 4x every) until [TryOnPolling.timeout] has
  /// been spent waiting; the API's 202 means keep waiting. A newer call (a
  /// reload, or the shopper coming to the 3D view) takes over and this loop
  /// ends. Once the API has answered 202, a failed ask (a dropped connection,
  /// a busy fitter) is only a late answer: it is asked again until the
  /// timeout rather than ending the wait.
  Future<void> _fit() async {
    final seq = ++_fitSeq;
    final polling = ref.read(tryOnPollingProvider);
    final repository = ref.read(tryOnRepositoryProvider);
    var waited = Duration.zero;
    var processing = false;
    for (var ask = 1; ; ask++) {
      TryOnFit? fit;
      Object? failure;
      try {
        fit = await repository.fit(postId);
      } on Object catch (error) {
        failure = error;
      }
      if (_disposed || seq != _fitSeq) return;
      if (failure != null) {
        final late =
            failure is ApiFailure &&
            (failure.status == 502 ||
                failure.status == 503 ||
                failure.status == 504);
        final terminal =
            failure is NoMeasurementsError ||
            isNotFound(failure) ||
            !(processing || late);
        if (terminal) {
          _fitFailed(failure);
          return;
        }
      } else if (!fit!.processing) {
        state = state.copyWith(phase: TryOnPhase.ready, glbUrl: fit.glbUrl);
        return;
      } else {
        processing = true;
      }
      final pause = polling.every * (1 + (ask ~/ 10).clamp(0, 3));
      if (polling.every == Duration.zero || waited + pause > polling.timeout) {
        state = state.copyWith(
          phase: TryOnPhase.failed,
          failure: TryOnFailure.timeout,
        );
        return;
      }
      waited += pause;
      await Future<void>.delayed(pause);
      if (_disposed || seq != _fitSeq) return;
    }
  }

  void _fitFailed(Object error) {
    if (error is NoMeasurementsError) {
      state = state.copyWith(phase: TryOnPhase.noMeasurements);
    } else if (isNotFound(error)) {
      state = state.copyWith(phase: TryOnPhase.notReady);
    } else {
      // The fitter is busy (503): the fit is late, not the look.
      final busy = error is ApiFailure && error.status == 503;
      state = state.copyWith(
        phase: TryOnPhase.failed,
        failure: busy ? TryOnFailure.timeout : TryOnFailure.load,
      );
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
