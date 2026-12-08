import 'dart:async';
import 'dart:typed_data';

import 'package:apparule/src/core/ui/countdown_ring.dart';
import 'package:apparule/src/core/ui/qc_hint_chip.dart';
import 'package:apparule/src/core/utils/capture_pose.dart';
import 'package:apparule/src/core/utils/formats.dart';
import 'package:apparule/src/core/utils/height_unit.dart';
import 'package:apparule/src/features/measurements/data/camera_service.dart';
import 'package:apparule/src/features/measurements/data/camera_service_fake.dart';
import 'package:apparule/src/features/measurements/data/capture_sample_catalog.dart';
import 'package:apparule/src/features/measurements/data/measurement_repository.dart';
import 'package:apparule/src/features/measurements/domain/capture_photo.dart';
import 'package:apparule/src/features/measurements/domain/measurement_exception.dart';
import 'package:apparule/src/features/measurements/domain/measurement_session.dart';
import 'package:apparule/src/features/measurements/presentation/manual_entry_view_model.dart';
import 'package:apparule/src/features/measurements/presentation/vault_actions.dart';
import 'package:apparule/src/features/profile/data/profile_repository.dart';
import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'capture_view_model.freezed.dart';
part 'capture_view_model.g.dart';

/// The searching beat between the viewfinder going live and the 3-2-1
/// arming (the canvas capture frames carry no
/// shutter — capture is automatic). Over the fake camera this simulates
/// the subject aligning with the silhouette; a live pose-detection
/// alignment signal replaces the timer when the real camera lands (§1
/// phase 4).
const Duration kCaptureAlignDelay = Duration(milliseconds: 1200);

/// The C6 state machine (mobile-implementation.md §10, M-10 two-pose):
/// camera (front, Pose 1 of 2) → camera (side, Pose 2 of 2) → height
/// (when not on file) → processing → results | qc-fail, with the
/// permission-denied dead end resolving to manual entry. A QC retry
/// re-enters the FAILING pose only — the counter never advances on
/// retry, and an accepted pose is never discarded.
enum CaptureStep { camera, height, processing, qcFail, results, permission }

/// Why the height step is showing again after a submit: the session is still
/// being measured (Continue reads it again), or it could not be measured
/// (Continue sends the photos again).
enum CaptureNotice { stillMeasuring, notMeasured }

@freezed
abstract class CaptureState with _$CaptureState {
  const factory CaptureState({
    @Default(CaptureStep.camera) CaptureStep step,

    /// The pose the viewfinder is capturing ("Pose 1 of 2"/"Pose 2 of 2"
    /// over-media bar title, M-9).
    @Default(CapturePose.front) CapturePose pose,

    /// The camera acquired and previewing.
    @Default(false) bool cameraReady,

    /// The Timer chip: off (default, Figma) only the shutter captures; on, the
    /// viewfinder arms the 3-2-1 by itself after the searching beat.
    @Default(false) bool autoTimer,

    /// Non-null while the 3-2-1 runs (MI-12).
    CountdownCount? countdown,

    /// Accepted frames — a pose-2 QC failure keeps [frontPhoto] (M-10:
    /// an accepted pose is never discarded; the retake resubmits it
    /// with the fresh side frame).
    CapturePhoto? frontPhoto,
    CapturePhoto? sidePhoto,

    /// Height is canonical cm; how it is entered and read is the account's
    /// height unit (C68). Pre-filled from the newest session — when on file,
    /// the height step is skipped (flows/vault.md §1). [unit] is the
    /// measurements list's unit.
    double? heightCm,
    @Default(MeasureUnit.inch) MeasureUnit unit,
    @Default(false) bool heightInvalid,

    /// Set when a submit came back to the height step without a result.
    CaptureNotice? notice,

    /// The `pending_save` result (results step).
    MeasurementSession? session,

    /// The field set [session] was measured with; the results switch re-reads
    /// the photos with the other one.
    MeasurementTemplate? template,

    /// First-failure-only QC wire code + its failing pose (qc-fail step).
    String? qcFailCode,
    CapturePose? qcFailPose,
    @Default(false) bool saving,

    /// Save landed — the screen routes to the vault (C7).
    @Default(false) bool saved,
  }) = _CaptureState;

  const CaptureState._();

  /// The frame the full-bleed processing/qc-fail surfaces draw: the
  /// failing pose's photo on qc-fail, the front frame elsewhere.
  Uint8List? get displayBytes => switch (step) {
    CaptureStep.qcFail =>
      (qcFailPose == CapturePose.side ? sidePhoto : frontPhoto)?.bytes,
    _ => frontPhoto?.bytes,
  };
}

/// C6's ViewModel (1:1 with `CaptureScreen`) — owns the two-pose capture
/// session flow; navigation stays the View's job.
@riverpod
class CaptureViewModel extends _$CaptureViewModel {
  Timer? _alignTimer;
  Timer? _countdownTimer;
  bool _capturing = false;

  /// Dispose-safe mirrors of the pending/saved state — Riverpod forbids
  /// touching `ref`/`state` inside onDispose, so the cleanup closure
  /// captures these fields and the service instances instead.
  String? _pendingSessionId;
  bool _sessionSaved = false;

  /// The session a submit stopped waiting for; Continue reads it again.
  String? _waitingSessionId;

  @override
  CaptureState build() {
    final camera = ref.watch(cameraServiceProvider);
    final repository = ref.watch(measurementRepositoryProvider);
    ref.onDispose(() {
      _alignTimer?.cancel();
      _countdownTimer?.cancel();
      // Leaving without saving purges the pending session ("Retake
      // discards" semantics, flows/vault.md §1) and releases the camera.
      if (_pendingSessionId case final pending? when !_sessionSaved) {
        unawaited(repository.discardSession(pending));
      }
      if (_waitingSessionId case final waiting?) {
        unawaited(repository.discardSession(waiting));
      }
      unawaited(camera.release());
    });
    // Microtask, not a direct call: the flow starts itself (the two-pose
    // sequence opens on the front viewfinder), and assigning state while
    // build() is still running is forbidden.
    unawaited(Future<void>.microtask(_start));
    return const CaptureState();
  }

  /// Acquires the camera for Pose 1 and pre-fills the account height
  /// (flows/vault.md §1: collected once, stored per account — when on
  /// file the height step is skipped after Pose 2).
  Future<void> _start() async {
    unawaited(_prefillHeight());
    try {
      await ref.read(cameraServiceProvider).initialize();
      if (!ref.mounted) return;
      state = state.copyWith(cameraReady: true);
      _armAutoCapture();
    } on CameraPermissionDeniedException {
      if (!ref.mounted) return;
      state = state.copyWith(step: CaptureStep.permission);
    }
  }

  Future<void> _prefillHeight() async {
    final height = await ref
        .read(measurementRepositoryProvider)
        .lastInputHeightCm();
    if (!ref.mounted || height == null) return;
    if (state.heightCm != null) return;
    state = state.copyWith(heightCm: height);
  }

  void setHeight(double? heightCm) {
    state = state.copyWith(heightCm: heightCm, heightInvalid: false);
  }

  void setUnit(MeasureUnit unit) {
    state = state.copyWith(unit: unit);
  }

  /// Arms the auto-capture: after the [kCaptureAlignDelay] searching
  /// beat the 3-2-1 starts on its own — no shutter exists (pages.md C6
  /// "silhouette overlay + countdown"; the canvas capture frames show no
  /// control layer). Leaving the screen cancels it (provider dispose).
  void _armAutoCapture() {
    _alignTimer?.cancel();
    if (!state.autoTimer) return;
    _alignTimer = Timer(kCaptureAlignDelay, _startCountdown);
  }

  void _disarmAutoCapture() {
    _alignTimer?.cancel();
    _countdownTimer?.cancel();
    if (state.countdown != null) state = state.copyWith(countdown: null);
  }

  /// The Timer chip: turns the automatic 3-2-1 on or off (the shutter always
  /// captures at once).
  void toggleAutoTimer() {
    final next = !state.autoTimer;
    state = state.copyWith(autoTimer: next);
    if (state.step != CaptureStep.camera || !state.cameraReady) return;
    if (next) {
      _armAutoCapture();
    } else {
      _disarmAutoCapture();
    }
  }

  /// The shutter: captures the current pose now, skipping the searching
  /// beat and any running countdown.
  Future<void> captureNow() async {
    if (state.step != CaptureStep.camera || !state.cameraReady) return;
    if (_capturing) return;
    _disarmAutoCapture();
    await _capturePose();
  }

  /// Help opens the guide over the viewfinder: nothing may fire behind it.
  void pauseCapture() => _disarmAutoCapture();

  /// The guide closed: re-arm the automatic capture when it is on.
  void resumeCapture() {
    if (state.step == CaptureStep.camera && state.cameraReady) {
      _armAutoCapture();
    }
  }

  /// Runs the 3-2-1 (MI-12), then captures the current pose on
  /// completion.
  void _startCountdown() {
    if (state.countdown != null || state.step != CaptureStep.camera) return;
    state = state.copyWith(countdown: CountdownCount.three);
    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      switch (state.countdown) {
        case CountdownCount.three:
          state = state.copyWith(countdown: CountdownCount.two);
        case CountdownCount.two:
          state = state.copyWith(countdown: CountdownCount.one);
        case CountdownCount.one || null:
          timer.cancel();
          unawaited(_capturePose());
      }
    });
  }

  /// Captures the current pose's frame, then advances the sequence:
  /// front → side (the counter's ONLY advance), side → height/submit.
  Future<void> _capturePose() async {
    if (_capturing) return;
    _capturing = true;
    final pose = state.pose;
    final CapturePhoto photo;
    try {
      photo = await ref.read(cameraServiceProvider).takePhoto(pose: pose);
    } finally {
      _capturing = false;
    }
    if (!ref.mounted) return;
    // New photos: a session still measuring the old ones is not theirs.
    if (_waitingSessionId case final waiting?) {
      _waitingSessionId = null;
      unawaited(
        ref.read(measurementRepositoryProvider).discardSession(waiting),
      );
    }
    switch (pose) {
      case CapturePose.front:
        state = state.copyWith(
          frontPhoto: photo,
          countdown: null,
          pose: CapturePose.side,
        );
        _armAutoCapture();
      case CapturePose.side:
        state = state.copyWith(sidePhoto: photo, countdown: null);
        if (state.heightCm != null) {
          await _submit();
        } else {
          // Height not on file — the §10 height step interposes before
          // the one-request upload.
          state = state.copyWith(step: CaptureStep.height);
        }
    }
  }

  /// Validates the height step (100–230 cm hard gate — unlike manual
  /// entry's advisory ranges, an implausible scale input breaks every
  /// output) and submits the session.
  Future<void> continueFromHeight() async {
    if (!heightInRange(state.heightCm)) {
      state = state.copyWith(heightInvalid: true);
      return;
    }
    state = state.copyWith(heightInvalid: false);
    await _submit();
  }

  /// One request carries both images + height (api.md `POST /measure`:
  /// `image_front` + `image_side` + `user_height_cm`).
  Future<void> _submit([MeasurementTemplate? chosen]) async {
    final front = state.frontPhoto;
    final side = state.sidePhoto;
    if (front == null || side == null) return;
    // A-10b: a scan maps the customer's full template; the capture screen
    // gates on a null template exactly like manual entry, so a missing
    // one here is a programming error, not a user state.
    final template = chosen ?? await ref.read(manualTemplateProvider.future);
    if (template == null) {
      throw StateError('capture submitted without a measurement template');
    }
    if (!ref.mounted) return;
    state = state.copyWith(step: CaptureStep.processing, notice: null);
    final repository = ref.read(measurementRepositoryProvider);
    try {
      final session =
          await _resumeWaiting(repository) ??
          await repository.submitCapture(
            front: front,
            side: side,
            userHeightCm: state.heightCm!,
            template: template,
          );
      _waitingSessionId = null;
      _pendingSessionId = session.id;
      if (!ref.mounted) return;
      state = state.copyWith(
        step: CaptureStep.results,
        session: session,
        template: template,
      );
    } on CaptureQcException catch (error) {
      _waitingSessionId = null;
      if (!ref.mounted) return;
      // Per-pose, first-failure-only — the repository already reports
      // exactly one code naming the failing pose (capture-qc.md §2).
      state = state.copyWith(
        step: CaptureStep.qcFail,
        qcFailCode: error.code,
        qcFailPose: error.pose,
      );
    } on CaptureUnavailableException catch (error) {
      // A session that can still get its result is kept for Continue to
      // read again; otherwise both photos stay and Continue sends them again.
      _waitingSessionId = error.sessionId;
      if (!ref.mounted) return;
      state = state.copyWith(
        step: CaptureStep.height,
        notice: error.sessionId == null
            ? CaptureNotice.notMeasured
            : CaptureNotice.stillMeasuring,
      );
    }
  }

  /// The result of the session an earlier submit stopped waiting for, or
  /// null when that session failed or is gone and the photos go again.
  Future<MeasurementSession?> _resumeWaiting(
    MeasurementRepository repository,
  ) async {
    final waiting = _waitingSessionId;
    if (waiting == null) return null;
    try {
      return await repository.resumeCapture(waiting);
    } on CaptureUnavailableException catch (error) {
      if (error.sessionId != null) rethrow;
      _waitingSessionId = null;
      return null;
    }
  }

  /// QC-fail "Retake": re-enters the FAILING pose's camera only — the
  /// pose counter never advances on retry, and the other pose's accepted
  /// frame is kept (flows/vault.md §1). A refusal about both photos
  /// together (`not_measurable`) keeps neither: both poses are retaken,
  /// from Pose 1.
  void retakeFailedPose() {
    final both = switch (state.qcFailCode) {
      final wire? => QcFailCode.fromWireName(wire)?.failsBothPoses ?? false,
      null => false,
    };
    final pose = both
        ? CapturePose.front
        : state.qcFailPose ?? CapturePose.front;
    state = state.copyWith(
      step: CaptureStep.camera,
      pose: pose,
      frontPhoto: both || pose == CapturePose.front ? null : state.frontPhoto,
      sidePhoto: both || pose == CapturePose.side ? null : state.sidePhoto,
      qcFailCode: null,
      qcFailPose: null,
    );
    _armAutoCapture();
  }

  /// Results "Retake" (quiet action): purges the pending session
  /// immediately and restarts the whole two-pose sequence at Pose 1.
  Future<void> retakeSession() async {
    if (state.session case final pending?) {
      await ref.read(measurementRepositoryProvider).discardSession(pending.id);
      _pendingSessionId = null;
    }
    if (!ref.mounted) return;
    state = state.copyWith(
      step: CaptureStep.camera,
      pose: CapturePose.front,
      frontPhoto: null,
      sidePhoto: null,
      session: null,
      qcFailCode: null,
      qcFailPose: null,
    );
    _armAutoCapture();
  }

  /// The results Women and Men switch: the account's measurement set (the one
  /// Settings edits) becomes [template], the pending session is discarded and
  /// the same two photos are read again with that set.
  Future<void> switchTemplate(MeasurementTemplate template) async {
    final session = state.session;
    if (session == null || state.template == template || state.saving) return;
    await ref.read(profileRepositoryProvider).setMeasurementTemplate(template);
    ref.invalidate(manualTemplateProvider);
    await ref.read(measurementRepositoryProvider).discardSession(session.id);
    _pendingSessionId = null;
    if (!ref.mounted) return;
    state = state.copyWith(session: null);
    await _submit(template);
  }

  /// "Save to vault" — flips the pending session `complete` through the
  /// VaultActions façade (its declared fan-out re-derives C7 AND the C9
  /// header's MI-11 freshness ring, D16); the View routes to C7 on
  /// [CaptureState.saved].
  Future<void> save() async {
    final session = state.session;
    if (session == null || state.saving) return;
    state = state.copyWith(saving: true);
    await ref.read(vaultActionsProvider.notifier).saveSession(session.id);
    _sessionSaved = true;
    if (!ref.mounted) return;
    state = state.copyWith(saving: false, saved: true);
  }

  /// The pencil on a result row: corrects one scanned value
  /// (`PATCH /sessions/{id}/measurements`, a `manual_correction` row).
  Future<void> correctMeasurement(String name, double valueCm) async {
    final session = state.session;
    if (session == null) return;
    final updated = await ref
        .read(measurementRepositoryProvider)
        .correctMeasurement(
          sessionId: session.id,
          name: name,
          valueCm: valueCm,
        );
    if (!ref.mounted) return;
    state = state.copyWith(session: updated);
  }

  /// The inline height field's sheet: true when the value sits in the
  /// 100–230 cm band, otherwise flags it and returns false.
  bool confirmHeight() {
    final valid = heightInRange(state.heightCm);
    state = state.copyWith(heightInvalid: !valid);
    return valid;
  }

  /// Dev-flavor QC selector (documented seam, mobile-implementation.md
  /// §10): points the fake camera's [CaptureSample.pose] frame at a
  /// `capture_samples.json` scenario so every capture-qc.md fail code —
  /// both poses' tables — is reproducible on demand. No-op over the live
  /// camera.
  void selectDevSample(CaptureSample sample) {
    final camera = ref.read(cameraServiceProvider);
    if (camera is! CameraServiceFake) return;
    switch (sample.pose) {
      case CapturePose.front:
        camera.frontSampleId = sample.id;
      case CapturePose.side:
        camera.sideSampleId = sample.id;
    }
  }
}
