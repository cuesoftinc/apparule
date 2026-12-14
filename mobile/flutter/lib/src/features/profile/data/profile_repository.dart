import 'package:apparule/src/features/profile/domain/profile.dart';
import 'package:apparule/src/features/reels/data/media_upload.dart'
    show UploadSource;
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'profile_repository.g.dart';

/// Abstract account repository — the C9 own header, the C9 edit-profile
/// form, and the B7 settings surface (mobile-implementation.md §3).
abstract class ProfileRepository {
  /// The signed-in user's account, or null when signed out.
  Future<Profile?> me();

  /// Edit profile (C9): display name, bio, and the optional X-10 tier-1
  /// location ("used to recommend nearby designers"). Null leaves a
  /// field unchanged; [clearLocation] removes the location outright.
  Future<Profile> updateMe({
    String? displayName,
    String? bio,
    ProfileLocation? location,
    bool clearLocation = false,
  });

  /// Sets the account photo from [photo], a square picture: uploads it as an
  /// avatar, then saves its media id on the account. [onProgress] gets the
  /// share sent (0 to 1) while it goes up. The account comes back with its
  /// new `avatarUrl`.
  Future<Profile> setAvatar(
    UploadSource photo, {
    void Function(double fraction)? onProgress,
  });

  /// Removes the account photo; the account shows its initials again.
  Future<Profile> removeAvatar();

  /// A-10: persists the manual-entry field set — set once by the manual
  /// sheet's chooser, editable in Settings; never clearable back to null.
  Future<Profile> setMeasurementTemplate(MeasurementTemplate template);

  /// R118: the body the 3D models show (Woman, Man or Unisex), asked once in
  /// onboarding and changeable in Settings.
  Future<Profile> setBodyChoice(BodyChoice choice);

  /// R118: the onboarding body step was skipped. It is not asked again, and
  /// the body stays unchosen, so the first portrait asks Woman or Man.
  Future<void> skipBodyStep();

  /// The length unit the person picked, `cm` or `in`: the one the measurements
  /// PDF is written in when an export names none.
  Future<void> setMeasurementUnit(String unit);

  /// The length unit saved on the account (`cm` or `in`); null until one is.
  Future<String?> measurementUnit();

  /// Saves the interface language (`en`, `fr`, `pt`, `sw` or `ar`) on the
  /// account, so its notifications, push and emails are written in it. A
  /// signed-out call is refused by the API and ignored.
  Future<void> setLanguage(String code);

  /// B7 Notifications sub-screen — persists the per-event toggle set
  /// (MI-18 optimistic at the ViewModel; the PATCH /me analogue).
  Future<Profile> setNotificationPrefs(NotificationPrefs prefs);

  /// B7 Privacy & consent sub-screen — nearby and model-training switches.
  Future<Profile> setPrivacyPrefs(PrivacyPrefs prefs);

  /// "Download my data" (B7 Account & data): the export bundle —
  /// account, measurement sessions, orders, saved looks, and consent
  /// records (the B4 rights links resolve here).
  Future<Map<String, Object?>> exportData();

  /// The delete-everything request (B7 Account & data danger ladder) —
  /// flips the account to deletion-pending; a 30-day grace period runs
  /// before removal (data-model.md §4).
  Future<Profile> requestDeletion();
}

/// Overridden per entrypoint (di.dart) — no default implementation exists
/// until the API wave lands `*Remote` (mobile-implementation.md §6).
@Riverpod(keepAlive: true)
ProfileRepository profileRepository(Ref ref) => throw UnimplementedError(
  'profileRepository must be overridden with a *Fake or *Remote '
  'implementation (mobile-implementation.md §6)',
);
