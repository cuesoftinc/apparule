import 'package:apparule/src/features/measurements/domain/measurement_template.dart';
import 'package:apparule/src/features/profile/domain/body_choice.dart';
import 'package:freezed_annotation/freezed_annotation.dart';

export 'package:apparule/src/features/measurements/domain/measurement_template.dart'
    show MeasurementTemplate;
export 'package:apparule/src/features/profile/domain/body_choice.dart';

part 'profile.freezed.dart';

/// Optional, self-attested location (X-10 tier 1 — sensitive PII, never
/// logged; data-model.md §2).
@freezed
abstract class ProfileLocation with _$ProfileLocation {
  const factory ProfileLocation({
    required String city,
    required String state,
    required String country,
  }) = _ProfileLocation;
}

/// One consent-ledger line (data-model.md §4; web `ConsentRecord`).
@freezed
abstract class ConsentRecord with _$ConsentRecord {
  const factory ConsentRecord({
    required String document,
    required String version,
    required DateTime acceptedAt,
  }) = _ConsentRecord;
}

/// Per-event notification toggles — the ratified B7-mobile Notifications
/// canvas rows (207:2). Richer than the web's four-key prefs (a canvas
/// iteration the mobile surface carries first); payment receipts and
/// delivery confirmations are always sent and carry no toggle.
@freezed
abstract class NotificationPrefs with _$NotificationPrefs {
  const factory NotificationPrefs({
    @Default(true) bool quotesOrderStatus,
    @Default(true) bool newRequests,
    @Default(true) bool likesComments,
    @Default(false) bool newFollowers,
    @Default(true) bool freshOutfits,
    @Default(true) bool freshnessReminders,
    @Default(false) bool emailDigest,
  }) = _NotificationPrefs;
}

/// Privacy toggles — the B7-mobile Privacy & consent canvas (207:7155): the
/// nearby-recommendations location use and the opt-in to train the
/// measurement model on the person's photos (off until granted; read from
/// the API's `model_training` consent record, the latest decision wins).
@freezed
abstract class PrivacyPrefs with _$PrivacyPrefs {
  const factory PrivacyPrefs({
    @Default(true) bool nearbyRecommendations,
    @Default(false) bool modelTraining,
    @Default(false) bool shareLinks,
    @Default(true) bool appearOnGuestLists,
  }) = _PrivacyPrefs;
}

/// How the account signs in, as the API's `sign_in_method` names it.
enum SignInMethod {
  emailCode,
  google,
  apple;

  /// Null for a value the API does not name.
  static SignInMethod? fromWire(Object? value) => switch (value) {
    'email' => SignInMethod.emailCode,
    'google' => SignInMethod.google,
    'apple' => SignInMethod.apple,
    _ => null,
  };
}

/// The signed-in account (C9 own / B7 settings) — the web `Account`
/// entity's mobile shape. Designer/monetization state deliberately lives
/// in the earnings feature's repository (C13/C14 domain), not here —
/// repositories never reference each other (mobile-implementation.md §3).
@freezed
abstract class Profile with _$Profile {
  const factory Profile({
    required String id,
    required String username,
    required String displayName,
    required String email,
    String? bio,
    String? avatarUrl,
    ProfileLocation? location,
    @Default(NotificationPrefs()) NotificationPrefs notificationPrefs,
    @Default(PrivacyPrefs()) PrivacyPrefs privacyPrefs,
    @Default(<ConsentRecord>[]) List<ConsentRecord> consent,
    @Default(false) bool deletionPending,

    /// A-10 manual-entry field set; null → the chooser interposes.
    MeasurementTemplate? measurementTemplate,

    /// The body the 3D models show (R118); Unisex until the account chooses.
    @Default(BodyChoice.neutral) BodyChoice bodyChoice,

    /// Null when the API does not say how the account signs in.
    SignInMethod? signInMethod,

    /// Whether the account is 13 to 17 (`age_band` `13_17`): the model
    /// training opt-in is never available to it.
    @Default(false) bool isTeen,
  }) = _Profile;
}
