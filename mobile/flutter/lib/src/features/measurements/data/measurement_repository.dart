import 'dart:typed_data';

import 'package:apparule/src/core/paging/paged_state.dart';
import 'package:apparule/src/core/utils/formats.dart';
import 'package:apparule/src/features/measurements/domain/capture_photo.dart';
import 'package:apparule/src/features/measurements/domain/measurement_exception.dart';
import 'package:apparule/src/features/measurements/domain/measurement_session.dart';
import 'package:apparule/src/features/measurements/domain/measurement_template.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'measurement_repository.g.dart';

/// Abstract measurement repository — the C6 capture session flow and the
/// C7 vault read/write through it (mobile-implementation.md §10;
/// flows/vault.md §1). The `*Remote` twin lands with the API wave and
/// fronts `POST /customers/me/sessions` (api.md §2) behind the same
/// interface.
abstract class MeasurementRepository {
  /// All saved (`complete`) vault sessions, newest first (C7).
  Future<List<MeasurementSession>> vaultSessions();

  /// One page of the saved vault sessions, newest first: the session
  /// history list.
  Future<PagedPage<MeasurementSession>> vaultSessionsPage({String? cursor});

  /// The height the newest session froze — pre-fills the per-session
  /// height step (flows/vault.md §1: stored per account; changing it
  /// never retro-scales old sessions).
  Future<double?> lastInputHeightCm();

  /// Submits the two-pose capture + height to the measure pipeline
  /// (api.md `POST /measure`: multipart `image_front` + `image_side` +
  /// `user_height_cm` — both images ride one request, M-10). Resolves to
  /// a `pending_save` session with per-measurement confidence
  /// (capture-qc.md §4); throws [CaptureQcException] naming the FIRST
  /// failing capture-qc.md code **and the failing pose** when QC rejects
  /// a frame — QC is per pose, front table first, and an accepted pose
  /// is never discarded by the other pose's failure.
  Future<MeasurementSession> submitCapture({
    required CapturePhoto front,
    required CapturePhoto side,
    required double userHeightCm,

    /// A-10b: a scan maps the customer's FULL tailor template — the fake
    /// speaks the recalibrated-pipeline contract ahead of the backend.
    required MeasurementTemplate template,

    /// R38: the optional weight beside the height, sent only when given.
    double? userWeightKg,

    /// Called each time the safety check is found starting (it scales to
    /// zero) and the photos are about to be sent again.
    void Function()? onSafetyCheckStarting,

    /// The capture attempt's key (flows/vault.md §1): the same photos sent
    /// again carry it, so the API answers the same session. A fresh one is
    /// made when null.
    String? idempotencyKey,
  });

  /// Waits again on the session a submit stopped waiting for (its
  /// [CaptureUnavailableException.sessionId]) and resolves to its result the
  /// way [submitCapture] does. A `pipeline_busy` session is late, not
  /// failed: it is kept and waited on again. A session that failed otherwise
  /// or is gone is discarded and throws [CaptureUnavailableException]
  /// without a session, so the capture sends the photos again.
  Future<MeasurementSession> resumeCapture(String sessionId);

  /// "Save to vault": flips a pending session `complete` so C7 lists it.
  Future<MeasurementSession> saveSession(String sessionId);

  /// "Retake": purges an unsaved session immediately (flows/vault.md §1).
  Future<void> discardSession(String sessionId);

  /// MI-13 manual entry: tape-measured values (canonical cm) become a
  /// `method: manual` session — `confidence: null`, human truth isn't
  /// scored (capture-qc.md §4). Saves straight into the vault. The form asks
  /// for [heightCm] (required there) and an optional [weightKg] (R130): a
  /// manual session with a height also builds the 3D body.
  Future<MeasurementSession> saveManualEntry(
    Map<String, double> valuesCm, {
    double? heightCm,
    double? weightKg,
  });

  /// `PATCH /sessions/{id}/measurements`: appends a `manual_correction` row
  /// for [name] and returns the session with that value replaced (no
  /// confidence, so the Verify chip clears). Works on a `pending_save` or a
  /// `complete` session.
  Future<MeasurementSession> correctMeasurement({
    required String sessionId,
    required String name,
    required double valueCm,
  });

  /// Deletes a saved vault session (the C7 history sheet's per-session
  /// delete, pages.md C7 = B4). Unknown ids are a no-op — deletes are
  /// idempotent.
  Future<void> deleteSession(String sessionId);

  /// Per-session export (features.md F2-9; api.md
  /// `POST /sessions/{id}/exports`) — resolves to the session's CSV
  /// document. The `*Remote` twin requests the served export; the fake
  /// renders the same shape locally.
  Future<String> exportSessionCsv(String sessionId);

  /// Per-session PDF export (features.md F2-9; api.md §2.2
  /// `POST /sessions/{id}/exports` with `{format: 'pdf'}`).
  /// The `*Remote` twin requests the served export; the fake
  /// renders the sample PDF locally. Every value is written in [unit], the
  /// length unit the person picked; with none given the API writes it in the
  /// unit saved on the account, inches when it has none.
  Future<Uint8List> exportSessionPdf(
    String sessionId, {
    MeasureUnit? unit,
  });
}

/// Overridden per entrypoint (di.dart) — no default implementation exists
/// until the API wave lands `*Remote` (mobile-implementation.md §6).
@Riverpod(keepAlive: true)
MeasurementRepository measurementRepository(Ref ref) =>
    throw UnimplementedError(
      'measurementRepository must be overridden with a *Fake or *Remote '
      'implementation (mobile-implementation.md §6)',
    );
