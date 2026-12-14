import 'dart:async';
import 'dart:typed_data';

import 'package:apparule/src/core/data/upload_gate_warmer.dart';
import 'package:apparule/src/core/ui/countdown_ring.dart';
import 'package:apparule/src/core/ui/qc_hint_chip.dart';
import 'package:apparule/src/core/utils/capture_pose.dart';
import 'package:apparule/src/core/utils/formats.dart';
import 'package:apparule/src/core/utils/height_unit.dart';
import 'package:apparule/src/features/measurements/data/camera_service.dart';
import 'package:apparule/src/features/measurements/data/camera_service_fake.dart';
import 'package:apparule/src/features/measurements/data/capture_draft_store.dart';
import 'package:apparule/src/features/measurements/data/capture_facing.dart';
import 'package:apparule/src/features/measurements/data/capture_sample_catalog.dart';
import 'package:apparule/src/features/measurements/data/light_meter.dart';
import 'package:apparule/src/features/measurements/data/measurement_repository.dart';
import 'package:apparule/src/features/measurements/domain/capture_photo.dart';
import 'package:apparule/src/features/measurements/domain/measurement_exception.dart';
import 'package:apparule/src/features/measurements/domain/measurement_session.dart';
import 'package:apparule/src/features/measurements/presentation/manual_entry_view_model.dart';
import 'package:apparule/src/features/measurements/presentation/vault_actions.dart';
import 'package:apparule/src/features/profile/data/measurement_unit_provider.dart';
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
enum CaptureStep {
  camera,
  height,
  processing,
  qcFail,
  results,
  permission,

  /// The photos were not measured for a reason no QC hint names: the state
  /// says what happened and what to do (`CaptureState.problem`).
  unavailable,
}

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

    /// A hardware camera is open but has not read a frame yet: the view is
    /// neither ready nor timed until its first light reading, so a camera that
    /// shows nothing is never called ready.
    @Default(false) bool awaitingLight,

    /// The lens in use and whether the device has another to switch to.
    @Default(CameraFacing.back) CameraFacing facing,
    @Default(false) bool canFlip,

    /// The Timer chip: off (default, Figma) only the shutter captures; on, the
    /// viewfinder arms the 3-2-1 by itself after the searching beat.
    @Default(false) bool autoTimer,

    /// The view is too dark to measure: the shutter and the timer wait for
    /// better light.
    @Default(false) bool tooDark,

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

    /// R38: the optional weight beside the height, canonical kg; null when
    /// left empty (the result then says it is less accurate).
    double? weightKg,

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

    /// The gateway's sentence for a refusal it answers before QC.
    String? qcFailMessage,

    /// Why the photos were not measured (unavailable step), and the API's
    /// sentence where the state shows it as given.
    CaptureProblem? problem,
    String? problemMessage,

    /// The safety check is starting after a quiet spell; the processing step
    /// says so while the photos are sent again.
    @Default(false) bool safetyStarting,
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
  StreamSubscription<double>? _lightSub;
  final LightGate _light = LightGate();
  bool _capturing = false;

  /// Dispose-safe mirrors of the pending/saved state — Riverpod forbids
  /// touching `ref`/`state` inside onDispose, so the cleanup closure
  /// captures these fields and the service instances instead.
  String? _pendingSessionId;
  bool _sessionSaved = false;

  /// The key of the attempt the current photos belong to (flows/vault.md
  /// §1): sending the same photos again reuses it; new photos start a new
  /// attempt.
  String? _attemptKey;

  /// The session a submit stopped waiting for; Continue reads it again.
  String? _waitingSessionId;

  @override
  CaptureState build() {
    final camera = ref.watch(cameraServiceProvider);
    final repository = ref.watch(measurementRepositoryProvider);
    final drafts = ref.watch(captureDraftStoreProvider);
    ref.onDispose(() {
      _alignTimer?.cancel();
      _countdownTimer?.cancel();
      unawaited(_lightSub?.cancel());
      // Leaving the results without saving purges the pending session
      // ("Retake discards" semantics, flows/vault.md §1) and its draft, and
      // releases the camera. Leaving before the photos were measured keeps
      // the draft: the vault offers it as an unsaved capture.
      if (_pendingSessionId case final pending? when !_sessionSaved) {
        unawaited(repository.discardSession(pending));
        unawaited(drafts.clear());
      }
      if (_waitingSessionId case final waiting?) {
        unawaited(repository.discardSession(waiting));
      }
      unawaited(camera.release(owner: this));
    });
    // Microtask, not a direct call: the flow starts itself (the two-pose
    // sequence opens on the front viewfinder), and assigning state while
    // build() is still running is forbidden.
    unawaited(Future<void>.microtask(_start));
    return CaptureState(unit: ref.read(measurementUnitProvider));
  }

  /// Acquires the camera for Pose 1 and pre-fills the account height
  /// (flows/vault.md §1: collected once, stored per account — when on
  /// file the height step is skipped after Pose 2).
  Future<void> _start() async {
    ref.read(uploadGateWarmerProvider).warm();
    unawaited(_prefillHeight());
    // A capture the app lost (the connection, or the app was killed) comes
    // back from its draft: both photos go again with the same key; a front
    // photo alone resumes at Pose 2.
    final draft = await ref.read(captureDraftStoreProvider).read();
    if (!ref.mounted) return;
    if (draft != null) {
      _attemptKey = draft.idempotencyKey;
      state = state.copyWith(
        frontPhoto: draft.front == null
            ? null
            : CapturePhoto(bytes: draft.front!),
        sidePhoto: draft.side == null ? null : CapturePhoto(bytes: draft.side!),
        heightCm: draft.heightCm ?? state.heightCm,
        weightKg: draft.weightKg ?? state.weightKg,
        pose: draft.front == null ? CapturePose.front : CapturePose.side,
      );
    }
    try {
      final camera = ref.read(cameraServiceProvider);
      await camera.initialize(
        facing: ref.read(captureFacingProvider),
        owner: this,
      );
      if (!ref.mounted) return;
      state = state.copyWith(
        cameraReady: true,
        awaitingLight: _awaitsLight(camera),
        facing: camera.facing,
        canFlip: camera.canFlip,
      );
      _watchLight(camera);
      if (draft != null && draft.complete) {
        await _resumeDraft();
        return;
      }
      _armAutoCapture();
    } on CameraPermissionDeniedException {
      if (draft != null && draft.complete) {
        // The photos are already taken: no camera is needed to send them.
        if (ref.mounted) await _resumeDraft();
        return;
      }
      if (!ref.mounted) return;
      state = state.copyWith(step: CaptureStep.permission);
    }
  }

  /// Both photos came back from the draft: send them, or ask the height
  /// first when it was never entered.
  Future<void> _resumeDraft() async {
    if (state.heightCm != null && heightInRange(state.heightCm)) {
      await _submit();
    } else {
      state = state.copyWith(step: CaptureStep.height);
    }
  }

  /// Keeps the accepted photos, the height and the attempt's key on the
  /// phone until they are measured (flows/vault.md §1).
  Future<void> _saveDraft() async {
    await ref
        .read(captureDraftStoreProvider)
        .write(
          CaptureDraft(
            front: state.frontPhoto?.bytes,
            side: state.sidePhoto?.bytes,
            heightCm: state.heightCm,
            weightKg: state.weightKg,
            idempotencyKey: _attemptKey,
          ),
        );
  }

  Future<void> _clearDraft() async {
    _attemptKey = null;
    await ref.read(captureDraftStoreProvider).clear();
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

  void setWeight(double? weightKg) {
    state = state.copyWith(weightKg: weightKg);
  }

  void setUnit(MeasureUnit unit) {
    state = state.copyWith(unit: unit);
    unawaited(ref.read(measurementUnitProvider.notifier).pick(unit));
  }

  /// Arms the auto-capture: after the [kCaptureAlignDelay] searching
  /// beat the 3-2-1 starts on its own — no shutter exists (pages.md C6
  /// "silhouette overlay + countdown"; the canvas capture frames show no
  /// control layer). Leaving the screen cancels it (provider dispose).
  void _armAutoCapture() {
    _alignTimer?.cancel();
    if (!state.autoTimer || state.tooDark || state.awaitingLight) return;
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

  /// The light meter feeds the dark / bright state: in the dark nothing
  /// fires and a running 3-2-1 stops; it re-arms when the light is back.
  void _watchLight(CameraService camera) {
    if (camera is! LightMeter) return;
    unawaited(_lightSub?.cancel());
    _lightSub = (camera as LightMeter).lightLevels.listen((luma) {
      final dark = _light.update(luma);
      if (!ref.mounted) return;
      if (state.awaitingLight) {
        state = state.copyWith(awaitingLight: false);
        if (!dark && state.step == CaptureStep.camera) _armAutoCapture();
      }
      if (dark == state.tooDark) return;
      state = state.copyWith(tooDark: dark);
      if (dark) {
        _disarmAutoCapture();
      } else if (state.step == CaptureStep.camera && state.cameraReady) {
        _armAutoCapture();
      }
    });
  }

  bool _flipping = false;

  static bool _awaitsLight(CameraService camera) =>
      camera is LightMeter && (camera as LightMeter).awaitsFirstReading;

  /// The flip control: switches between the back and front lens and keeps
  /// the choice for the session. Not while a photo is being taken.
  Future<void> flipCamera() async {
    if (state.step != CaptureStep.camera || !state.cameraReady) return;
    if (!state.canFlip || _flipping || _capturing) return;
    if (state.countdown != null) return;
    _flipping = true;
    _disarmAutoCapture();
    // The other lens sees other light: judge it afresh.
    _light.reset();
    state = state.copyWith(
      cameraReady: false,
      tooDark: false,
      awaitingLight: _awaitsLight(ref.read(cameraServiceProvider)),
    );
    final camera = ref.read(cameraServiceProvider);
    try {
      final facing = await camera.flip();
      if (!ref.mounted) return;
      ref.read(captureFacingProvider.notifier).choose(facing);
      state = state.copyWith(facing: facing);
    } finally {
      _flipping = false;
      if (ref.mounted) {
        state = state.copyWith(cameraReady: camera.isReady);
        _armAutoCapture();
      }
    }
  }

  /// The shutter: captures the current pose now, skipping the searching
  /// beat and any running countdown.
  Future<void> captureNow() async {
    if (state.step != CaptureStep.camera || !state.cameraReady) return;
    if (_capturing || state.tooDark || state.awaitingLight) return;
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
    if (state.countdown != null ||
        state.step != CaptureStep.camera ||
        state.tooDark) {
      return;
    }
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
        // A new photo is a new attempt.
        _attemptKey = null;
        state = state.copyWith(
          frontPhoto: photo,
          countdown: null,
          pose: CapturePose.side,
        );
        unawaited(_saveDraft());
        _armAutoCapture();
      case CapturePose.side:
        _attemptKey = null;
        state = state.copyWith(sidePhoto: photo, countdown: null);
        await _saveDraft();
        if (!ref.mounted) return;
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
    state = state.copyWith(
      step: CaptureStep.processing,
      safetyStarting: false,
      problem: null,
      problemMessage: null,
      notice: null,
    );
    final repository = ref.read(measurementRepositoryProvider);
    try {
      final session =
          await _resumeWaiting(repository) ??
          await _send(repository, front, side, template);
      if (session == null) return;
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
      // The photos were read: the retake is a new attempt, and the failing
      // photo leaves the draft (an accepted pose stays).
      _attemptKey = null;
      final both = QcFailCode.fromWireName(error.code)?.failsBothPoses ?? false;
      unawaited(
        ref
            .read(captureDraftStoreProvider)
            .write(
              CaptureDraft(
                front: both || error.pose == CapturePose.front
                    ? null
                    : state.frontPhoto?.bytes,
                side: both || error.pose == CapturePose.side
                    ? null
                    : state.sidePhoto?.bytes,
                heightCm: state.heightCm,
              ),
            ),
      );
      // Per-pose, first-failure-only — the repository already reports
      // exactly one code naming the failing pose (capture-qc.md §2).
      state = state.copyWith(
        step: CaptureStep.qcFail,
        qcFailCode: error.code,
        qcFailPose: error.pose,
        qcFailMessage: error.message,
        safetyStarting: false,
      );
    } on CaptureUnavailableException catch (error) {
      // A session that can still get its result is kept for Continue (or
      // Try Again) to read again; the height step says it is still being
      // measured, unless the reads themselves failed, which has its state.
      _waitingSessionId = error.sessionId;
      if (!ref.mounted) return;
      if (error.sessionId != null &&
          error.problem != CaptureProblem.resultsUnreachable) {
        state = state.copyWith(
          step: CaptureStep.height,
          notice: CaptureNotice.stillMeasuring,
          safetyStarting: false,
        );
        return;
      }
      // Photos that were in but not measured go again as a new attempt with
      // a new key: the API answers the old key with the finished session and
      // takes no photos (flows/vault.md, pipeline slow or down).
      if (error.problem == CaptureProblem.measuring) {
        _attemptKey = null;
        unawaited(_saveDraft());
        state = state.copyWith(
          step: CaptureStep.height,
          notice: CaptureNotice.notMeasured,
          safetyStarting: false,
        );
        return;
      }
      // Both photos stay; every other reason has its own state, which names
      // it and, where sending again can help, offers it.
      state = state.copyWith(
        step: CaptureStep.unavailable,
        problem: error.problem,
        problemMessage: error.message,
        safetyStarting: false,
      );
    }
  }

  /// Sends the photos: the attempt's key goes into the draft before they
  /// leave, so a send after a lost connection or a restart is the same
  /// attempt. Null when the capture closed meanwhile.
  Future<MeasurementSession?> _send(
    MeasurementRepository repository,
    CapturePhoto front,
    CapturePhoto side,
    MeasurementTemplate template,
  ) async {
    final key = _attemptKey ??= newIdempotencyKey();
    await _saveDraft();
    if (!ref.mounted) return null;
    return repository.submitCapture(
      front: front,
      side: side,
      userHeightCm: state.heightCm!,
      userWeightKg: state.weightKg,
      template: template,
      onSafetyCheckStarting: () {
        if (ref.mounted) state = state.copyWith(safetyStarting: true);
      },
      idempotencyKey: key,
    );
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
      // The kept session is gone: the photos go again as a new attempt.
      _attemptKey = null;
      return null;
    }
  }

  /// "Try Again" on the unavailable step: the same photos and height go again,
  /// with the same key, or a new one once the measuring itself failed.
  Future<void> retrySubmit() => _submit();

  /// Tape entry instead of the photos: the draft goes, so the vault offers no
  /// unsaved capture.
  Future<void> abandonForManualEntry() => _clearDraft();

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
      qcFailMessage: null,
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
    await _clearDraft();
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
    // The same photos read with the other set are a new attempt.
    _attemptKey = null;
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
    // Saved: nothing is left to send.
    await _clearDraft();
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
