import 'dart:async';

import 'package:apparule/src/features/profile/data/profile_repository.dart';
import 'package:apparule/src/features/profile/domain/profile.dart';
import 'package:apparule/src/features/reels/data/media_upload.dart'
    show UploadSource;

/// `--dart-define=SAMPLE_SETTINGS=states` draws the Settings Loading and Error
/// states and the Delete Confirm Loading and Error states on a phone: the
/// account read made when Settings opens waits 15 s and then fails, every
/// other read answers, and the deletion request waits 15 s and then fails.
class ProfileRepositoryStates implements ProfileRepository {
  ProfileRepositoryStates(this._inner);

  final ProfileRepository _inner;
  int _reads = 0;

  @override
  Future<Profile?> me() async {
    _reads++;
    if (_reads == 2) {
      await Future<void>.delayed(const Duration(seconds: 15));
      throw StateError('sample settings error');
    }
    return _inner.me();
  }

  @override
  Future<Profile> requestDeletion() async {
    await Future<void>.delayed(const Duration(seconds: 15));
    throw StateError('sample deletion error');
  }

  @override
  Future<Profile> updateMe({
    String? displayName,
    String? bio,
    ProfileLocation? location,
    bool clearLocation = false,
  }) => _inner.updateMe(
    displayName: displayName,
    bio: bio,
    location: location,
    clearLocation: clearLocation,
  );

  @override
  Future<Profile> setAvatar(
    UploadSource photo, {
    void Function(double fraction)? onProgress,
  }) => _inner.setAvatar(photo, onProgress: onProgress);

  @override
  Future<Profile> removeAvatar() => _inner.removeAvatar();

  @override
  Future<Profile> setMeasurementTemplate(MeasurementTemplate template) =>
      _inner.setMeasurementTemplate(template);

  @override
  Future<Profile> setBodyChoice(BodyChoice choice) =>
      _inner.setBodyChoice(choice);

  @override
  Future<void> skipBodyStep() => _inner.skipBodyStep();

  @override
  Future<String?> measurementUnit() => _inner.measurementUnit();

  @override
  Future<void> setMeasurementUnit(String unit) =>
      _inner.setMeasurementUnit(unit);

  @override
  Future<void> setLanguage(String code) => _inner.setLanguage(code);

  @override
  Future<Profile> setNotificationPrefs(NotificationPrefs prefs) =>
      _inner.setNotificationPrefs(prefs);

  @override
  Future<Profile> setPrivacyPrefs(PrivacyPrefs prefs) =>
      _inner.setPrivacyPrefs(prefs);

  @override
  Future<Map<String, Object?>> exportData() => _inner.exportData();
}
