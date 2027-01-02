import 'package:freezed_annotation/freezed_annotation.dart';

part 'measurement_session.freezed.dart';

/// Session lifecycle (flows/vault.md §1): a capture result exists as
/// `pending_save` until "Save to vault" flips it `complete`; "Retake"
/// purges it.
enum SessionStatus {
  pendingSave('pending_save'),
  complete('complete');

  const SessionStatus(this.wireName);

  /// The flows/vault.md wire name.
  final String wireName;

  static SessionStatus fromWireName(String name) => values.firstWhere(
    (status) => status.wireName == name,
    orElse: () => SessionStatus.complete,
  );
}

/// One measurement row (data-model.md MEASUREMENT; capture-qc.md §4).
@freezed
abstract class Measurement with _$Measurement {
  const factory Measurement({
    required String id,
    required String name,
    required double valueCm,

    /// Per-measurement confidence (capture-qc.md §4) — `< 0.7` renders
    /// the low-confidence chip; manual entries carry `null` (human truth
    /// isn't scored).
    double? confidence,

    /// Wire provenance (`pipeline` / `manual_correction`, api.md §2) —
    /// read through [measurementSource], so a typed value never says it
    /// came from photos.
    @Default('pipeline') String source,

    /// A photo reads this measure less well (`less_certain`, api.md §2): the
    /// lists mark it and a value the person typed stands in for it.
    @Default(false) bool lessCertain,

    /// The length was taken to the floor (`to_floor`): its label says so.
    @Default(false) bool toFloor,
  }) = _Measurement;
}

/// A measurement session (data-model.md; web mock seed parity) — the C6
/// capture result and the C7 vault row share this shape.
@freezed
abstract class MeasurementSession with _$MeasurementSession {
  const factory MeasurementSession({
    required String id,

    /// Wire method identifier: `mediapipe_2d_v2` (current pipeline,
    /// capture-qc.md §3), `manual`, or historical `mediapipe_2d` — kept
    /// as the wire string because the set is additive by design (§10:
    /// the SMPL method joins without rework).
    required String method,
    required SessionStatus status,
    required List<Measurement> measurements,
    required DateTime createdAt,

    /// The height the session froze (`user_height_cm`, api.md
    /// `POST /measure`); changing your height never retro-scales old
    /// sessions (flows/vault.md §1). Manual sessions may omit it.
    double? inputHeightCm,

    /// The optional weight typed beside the height (R38); null when the scan
    /// was measured without one.
    double? inputWeightKg,

    /// The result's own flag (`meta.weight_missing`) when the API sends one;
    /// it wins over the echoed weight.
    bool? weightMissingFlag,

    /// The result's own height flag (`pipeline_meta.qc.height_suspect`,
    /// capture-qc.md §3) when the API sends one: the scan does not fit the
    /// typed height.
    bool? heightSuspectFlag,
  }) = _MeasurementSession;

  const MeasurementSession._();

  /// The manual-entry method (MI-13) — drives the scan/manual card axis.
  bool get isManual => isManualMethod(method);

  /// R38: a scan measured without a weight reads its girths less accurately.
  /// A manual entry is tape truth and never asks.
  bool get weightMissing =>
      !isManual && (weightMissingFlag ?? inputWeightKg == null);

  /// F2-4: the results look inconsistent with the typed height, so the
  /// result asks to double-check it. A manual entry has no height.
  bool get heightSuspect => !isManual && heightSuspectFlag == true;
}

/// Whether a wire method identifier is a manual entry; any other method is
/// a scan. Screens show "Scan" or "Manual Entry", never the wire string.
bool isManualMethod(String method) => method == 'manual';

/// Where a value came from: `pipeline` (read from photos) or
/// `manual_correction` (typed). The API files a typed session's rows as
/// `pipeline` too, so the session's method decides first.
String measurementSource(String method, Object? wire) => isManualMethod(method)
    ? 'manual_correction'
    : wire as String? ?? 'pipeline';

/// Under this a scan's per-measurement confidence asks for the value to be
/// checked (capture-qc.md §4; web `LOW_CONFIDENCE`).
const double kLowConfidence = 0.7;

/// Whether [measurement] is marked for a check: the server says a photo reads
/// it less well, or its confidence is low. A typed value carries neither.
bool needsVerify(Measurement measurement) {
  final confidence = measurement.confidence;
  return measurement.lessCertain ||
      (confidence != null && confidence < kLowConfidence);
}
