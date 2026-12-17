import 'dart:async';

import 'package:apparule/src/core/data/api_errors.dart' show isRateLimited;
import 'package:apparule/src/core/data/not_found.dart' show isNotFound;
import 'package:apparule/src/features/body/data/portrait_repository.dart';
import 'package:apparule/src/features/profile/data/profile_repository.dart';
import 'package:apparule/src/features/profile/domain/body_choice.dart';
import 'package:apparule/src/features/profile/presentation/settings_view_model.dart';
import 'package:apparule/src/features/tryon/data/try_on_repository.dart'
    show
        ConsentRequiredError,
        NoPersonError,
        PhotoConsent,
        RenderUnavailableError;
import 'package:apparule/src/features/tryon/domain/render_limit.dart';
import 'package:apparule/src/features/tryon/domain/try_on_render.dart';
import 'package:apparule/src/features/tryon/presentation/try_on_view_model.dart'
    show
        TryOnPhotoPhase,
        TryOnPolling,
        TryOnTab,
        photoPhaseOfFailure,
        tryOnPollingProvider;
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The last portrait this session knew, held in memory only: it is private to
/// the person, so neither it nor its signed URL is ever written to disk.
class MeasurePortraitCache {
  TryOnRender? latest;
}

/// The app-wide in-memory portrait cache.
final Provider<MeasurePortraitCache> measurePortraitCacheProvider =
    Provider<MeasurePortraitCache>((ref) => MeasurePortraitCache());

/// Where the Measure tab's portrait stands.
@immutable
class MeasurePortraitState {
  const MeasurePortraitState({
    this.checking = true,
    this.tab = TryOnTab.photo,
    this.photo = TryOnPhotoPhase.rendering,
    this.renderLimit,
    this.photoUrl,
    this.personKind,
  });

  /// Waiting for the first answer, so it is not yet known whether a portrait
  /// is offered: the panel draws bones in the loaded layout.
  final bool checking;
  final TryOnTab tab;
  final TryOnPhotoPhase photo;

  /// Which limit refused the portrait and when it lifts, while [photo] is
  /// [TryOnPhotoPhase.rateLimited].
  final RenderLimit? renderLimit;

  /// The signed URL of the portrait shown (the previous one while a new one
  /// is made); held in memory only.
  final String? photoUrl;
  final TryOnPersonKind? personKind;

  MeasurePortraitState copyWith({
    bool? checking,
    TryOnTab? tab,
    TryOnPhotoPhase? photo,
    RenderLimit? renderLimit,
    String? photoUrl,
    TryOnPersonKind? personKind,
    bool clearPhoto = false,
  }) => MeasurePortraitState(
    checking: checking ?? this.checking,
    tab: tab ?? this.tab,
    photo: photo ?? this.photo,
    renderLimit: photo == null ? renderLimit ?? this.renderLimit : renderLimit,
    photoUrl: clearPhoto ? null : photoUrl ?? this.photoUrl,
    personKind: clearPhoto ? null : personKind ?? this.personKind,
  );

  /// Whether the portrait is offered at all, so the panel has its Photo and
  /// 3D views.
  bool get photoOn => photo != TryOnPhotoPhase.off;

  /// The view drawn: the 3D body alone when the portrait is not offered.
  TryOnTab get shownTab => photoOn ? tab : TryOnTab.threeD;
}

/// The Measure tab portrait's ViewModel: reads the latest portrait, asks for
/// one from the person's front capture photo (polling while it is made), and
/// holds the view they are on. The same states, polling and consent rules as
/// Try On's picture, except that the stored photo consent is read first: never
/// answered asks the question and Not Now shows the 3D body, neither sending
/// a request (web `useMeasurePortrait`).
final NotifierProvider<MeasurePortraitViewModel, MeasurePortraitState>
measurePortraitViewModelProvider =
    NotifierProvider.autoDispose<
      MeasurePortraitViewModel,
      MeasurePortraitState
    >(MeasurePortraitViewModel.new);

class MeasurePortraitViewModel extends Notifier<MeasurePortraitState> {
  bool _disposed = false;

  /// Counts the requests: one that is no longer the latest stops.
  int _seq = 0;

  /// The person said Not Now: there is no portrait without their photo.
  bool _consentDeclined = false;

  @override
  MeasurePortraitState build() {
    _disposed = false;
    ref.onDispose(() => _disposed = true);
    unawaited(Future<void>.microtask(_start));
    return const MeasurePortraitState();
  }

  /// Photo or 3D. Coming back to Photo after the portrait was deleted makes
  /// a new one.
  void selectTab(TryOnTab tab) {
    state = state.copyWith(tab: tab);
    if (tab == TryOnTab.photo &&
        state.photoOn &&
        state.photo == TryOnPhotoPhase.removed) {
      unawaited(_request());
    }
  }

  /// A new capture was saved: the portrait is asked for again, the old one
  /// staying until the new one lands. After a Not Now nothing is asked.
  void refresh() {
    if (state.checking ||
        !state.photoOn ||
        state.photo == TryOnPhotoPhase.declined) {
      return;
    }
    unawaited(_request(silent: state.photoUrl != null));
  }

  /// Asks again after a failure or a rate limit.
  void retry() => unawaited(_request());

  /// Woman or Man, answered when the portrait asked which body to show: the
  /// choice is recorded as the account's body (Settings > Body), what it makes
  /// stale is dropped, and the portrait is asked for again in that body's
  /// clothing. A write that fails shows Try Again.
  Future<void> chooseBody(BodyChoice choice) async {
    state = state.copyWith(photo: TryOnPhotoPhase.rendering);
    try {
      await ref.read(profileRepositoryProvider).setBodyChoice(choice);
    } on Object {
      if (_disposed) return;
      state = state.copyWith(photo: TryOnPhotoPhase.failed);
      return;
    }
    if (_disposed) return;
    dropBodyReads(ref);
    ref.invalidate(settingsViewModelProvider);
    await _request();
  }

  /// The body question was closed unanswered: Try Again asks it again.
  void bodyChoiceDismissed() {
    if (state.photo != TryOnPhotoPhase.bodyChoiceNeeded) return;
    state = state.copyWith(photo: TryOnPhotoPhase.failed);
  }

  /// The portrait on screen did not load (its signed URL may have expired):
  /// it is forgotten and Try Again asks for it afresh.
  void imageFailed() {
    if (state.photo != TryOnPhotoPhase.ready) return;
    ref.read(measurePortraitCacheProvider).latest = null;
    state = state.copyWith(photo: TryOnPhotoPhase.failed, clearPhoto: true);
  }

  Future<void> allow() async {
    state = state.copyWith(photo: TryOnPhotoPhase.rendering);
    try {
      await ref.read(portraitRepositoryProvider).setPhotoConsent(allowed: true);
    } on Object {
      if (_disposed) return;
      state = state.copyWith(photo: TryOnPhotoPhase.failed);
      return;
    }
    if (_disposed) return;
    _consentDeclined = false;
    await _request();
  }

  /// Not Now: with no photo sent there is no portrait, so the Measure tab
  /// shows the 3D body; the Photo view keeps a button that asks again. The
  /// server keeps the answer, so later launches do not ask on their own.
  Future<void> decline() async {
    _consentDeclined = true;
    _seq++;
    _declined();
    try {
      await ref
          .read(portraitRepositoryProvider)
          .setPhotoConsent(allowed: false);
    } on Object {
      // The answer only spares the next visit the question.
    }
  }

  /// Removes the person's portraits; throws when the server could not,
  /// leaving the portrait as it was.
  Future<void> deletePortrait() async {
    await ref.read(portraitRepositoryProvider).deletePortrait();
    if (_disposed) return;
    _seq++;
    ref.read(measurePortraitCacheProvider).latest = null;
    state = state.copyWith(
      photo: TryOnPhotoPhase.removed,
      tab: TryOnTab.threeD,
      checking: false,
      clearPhoto: true,
    );
  }

  Future<void> _start() async {
    // A portrait is only ever made from the person's photo: the stored
    // consent is read first, and without it nothing is asked for (the server
    // would answer 409 consent_required). A read that fails asks as before.
    final consent = ref
        .read(portraitRepositoryProvider)
        .photoConsent()
        .then<PhotoConsent?>((answer) => answer, onError: (Object _) => null);
    final cache = ref.read(measurePortraitCacheProvider);
    var shown = cache.latest;
    if (shown == null) {
      try {
        final latest = await ref.read(portraitRepositoryProvider).latest();
        if (_disposed) return;
        if (latest != null && latest.failed) {
          // Shown as failed, not asked for again by itself: asking queues a
          // new render, which Try Again does.
          state = state.copyWith(
            checking: false,
            photo: photoPhaseOfFailure(latest),
          );
          return;
        }
        if (latest != null && latest.ready) {
          shown = latest;
          cache.latest = latest;
        }
      } on Object {
        // No latest to show at once: the request below makes one.
      }
    }
    if (shown != null) {
      state = state.copyWith(
        checking: false,
        photo: TryOnPhotoPhase.ready,
        photoUrl: shown.imageUrl,
        personKind: shown.personKind,
      );
    }
    final stored = await consent;
    if (_disposed) return;
    if (stored == PhotoConsent.unasked) {
      // Never answered: the question, and no ask.
      state = state.copyWith(
        photo: TryOnPhotoPhase.consentNeeded,
        checking: false,
      );
      return;
    }
    if (stored == PhotoConsent.declined) {
      // A Not Now kept by the server: the 3D body, and no ask.
      _consentDeclined = true;
      _declined();
      return;
    }
    await _request(silent: shown != null);
  }

  void _declined() => state = state.copyWith(
    photo: TryOnPhotoPhase.declined,
    tab: TryOnTab.threeD,
    checking: false,
  );

  void _off() => state = state.copyWith(
    photo: TryOnPhotoPhase.off,
    tab: TryOnTab.threeD,
    checking: false,
  );

  /// Asks for the portrait, and again every [TryOnPolling.every] while it is
  /// being made, up to [TryOnPolling.renderTimeout]. A portrait already on
  /// screen stays undimmed until the server says the new one is still being
  /// made. Before asking again it reads whether the render failed: asking
  /// after a failure would queue a new one, so a failure shows Try Again.
  Future<void> _request({bool silent = false}) async {
    final seq = ++_seq;
    if (!silent && !state.checking) {
      state = state.copyWith(photo: TryOnPhotoPhase.rendering);
    }
    final polling = ref.read(tryOnPollingProvider);
    final asks = polling.every.inMicroseconds == 0
        ? 1
        : (polling.renderTimeout.inMicroseconds / polling.every.inMicroseconds)
              .ceil();
    final repository = ref.read(portraitRepositoryProvider);
    var consentChecked = false;
    var ask = 1;
    while (true) {
      if (ask > 1) {
        final failed = await _failedOnServer(repository);
        if (_disposed || seq != _seq) return;
        if (failed != null) {
          state = state.copyWith(
            checking: false,
            photo: photoPhaseOfFailure(failed),
          );
          return;
        }
      }
      final TryOnRender result;
      try {
        result = await repository.render();
      } on Object catch (error) {
        if (_disposed || seq != _seq) return;
        if (error is ConsentRequiredError) {
          var stored = PhotoConsent.unasked;
          if (!consentChecked) {
            // Once only: the stored answer may already be yes, or a Not Now
            // from an earlier launch that is not asked again.
            consentChecked = true;
            try {
              stored = await repository.photoConsent();
            } on Object {
              stored = PhotoConsent.unasked;
            }
            if (_disposed || seq != _seq) return;
            if (stored == PhotoConsent.allowed) continue;
          }
          if (_consentDeclined || stored == PhotoConsent.declined) {
            _declined();
          } else {
            state = state.copyWith(
              photo: TryOnPhotoPhase.consentNeeded,
              checking: false,
            );
          }
        } else if (error is BodyChoiceRequiredError) {
          state = state.copyWith(
            photo: TryOnPhotoPhase.bodyChoiceNeeded,
            checking: false,
          );
        } else if (error is NoPersonError ||
            error is RenderUnavailableError ||
            isNotFound(error)) {
          _off();
        } else if (!silent) {
          state = state.copyWith(
            checking: false,
            photo: isRateLimited(error)
                ? TryOnPhotoPhase.rateLimited
                : TryOnPhotoPhase.failed,
            renderLimit: isRateLimited(error) ? RenderLimit.of(error) : null,
          );
        } else {
          state = state.copyWith(checking: false);
        }
        return;
      }
      if (_disposed || seq != _seq) return;
      if (result.failed) {
        state = state.copyWith(
          checking: false,
          photo: photoPhaseOfFailure(result),
        );
        return;
      }
      if (result.ready) {
        ref.read(measurePortraitCacheProvider).latest = result;
        state = state.copyWith(
          checking: false,
          photo: TryOnPhotoPhase.ready,
          photoUrl: result.imageUrl,
          personKind: result.personKind,
        );
        return;
      }
      if (state.photo != TryOnPhotoPhase.rendering || state.checking) {
        state = state.copyWith(
          checking: false,
          photo: TryOnPhotoPhase.rendering,
        );
      }
      if (ask >= asks) {
        state = state.copyWith(photo: TryOnPhotoPhase.failed);
        return;
      }
      ask++;
      await Future<void>.delayed(polling.every);
      if (_disposed || seq != _seq) return;
    }
  }

  /// Whether the server holds the portrait as failed; a read that does not
  /// answer is not taken for a failure.
  static Future<TryOnRender?> _failedOnServer(
    PortraitRepository repository,
  ) async {
    try {
      return await repository.failure();
    } on Object {
      return null;
    }
  }
}
