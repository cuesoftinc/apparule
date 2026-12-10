import 'package:apparule/src/core/utils/capture_pose.dart';

/// A capture rejected by QC (capture-qc.md §1–2): [code] is the wire fail
/// code from the `422 {error: {code, message, guidance, pose}}` envelope
/// (flows/vault.md §1) — the FIRST failing check in table order **within
/// the failing pose**, never a list. QC is per pose (M-10): [pose] names
/// which photo failed, the client re-enters that pose's camera only, and
/// an accepted pose is never discarded. Presentation maps [code] 1:1 onto
/// `QcFailCode` for the QCHintChip's canonical guidance copy
/// (`arms_position` copy is pose-contextual).
class CaptureQcException implements Exception {
  const CaptureQcException(this.code, {required this.pose, this.message});

  /// Wire fail code, e.g. `not_frontal` / `not_side_profile`.
  final String code;

  /// The failing pose — the retake re-enters this pose's camera.
  final CapturePose pose;

  /// The upload gateway's own sentence for a refusal it answers before QC
  /// (flows/upload-gate.md: the app shows it as given); null for QC codes.
  final String? message;

  @override
  String toString() => 'CaptureQcException($code, pose: ${pose.wireName})';
}

/// Why photos were not measured when no QC hint names it; each has its own
/// state that says what happened and what to do.
enum CaptureProblem {
  /// The connection dropped before the photos were in: they stay and can be
  /// sent again with the same key.
  network,

  /// The photos uploaded but the measuring failed or took too long; the
  /// next send is a new attempt with a new key (flows/vault.md).
  measuring,

  /// The photos uploaded but their result could not be read; sending again
  /// with the same key reads it.
  resultsUnreachable,

  /// The API answered with an error no other state names.
  server,

  /// The safety check did not answer, even after the wait for it to start.
  safetyUnavailable,

  /// Several refusals paused this account's uploads (429 `uploads_paused`).
  uploadsPaused,

  /// A capture limit or the daily upload quota (429 `rate_limited`); the
  /// API's sentence names when the next capture goes through.
  limited,

  /// This deployment takes no photos (503 `capability_unavailable`).
  uploadsOff,

  /// The account turned "Process My Photos to Estimate Measurements" off in
  /// Privacy settings (409 `ai_processing_off`); tape entry stays open.
  photoProcessingOff,
}

/// A capture that could not be measured for a reason no QC hint names.
/// [problem] picks the state; [message] is the API's sentence where the
/// state shows it as given (the pause names its own end).
class CaptureUnavailableException implements Exception {
  const CaptureUnavailableException([
    this.reason,
    this.problem = CaptureProblem.network,
    this.message,
  ]) : sessionId = null;

  /// The photos are in and the session can still get its result: it is
  /// kept, and `MeasurementRepository.resumeCapture` reads it again.
  const CaptureUnavailableException.kept(
    this.reason,
    String this.sessionId, [
    this.problem = CaptureProblem.measuring,
  ]) : message = null;

  final String? reason;
  final CaptureProblem problem;
  final String? message;

  /// Set when the session can still get its result (the wait ran out, the
  /// network dropped, or common called it `pipeline_busy`): the session is
  /// kept and `MeasurementRepository.resumeCapture` reads it again.
  final String? sessionId;

  @override
  String toString() => 'CaptureUnavailableException($reason, ${problem.name})';
}
