import 'package:apparule/src/features/earnings/presentation/payout_account_view_model.dart';
import 'package:apparule/src/features/profile/data/profile_repository.dart';
import 'package:apparule/src/features/profile/data/signed_in_viewer.dart';
import 'package:apparule/src/features/profile/domain/profile.dart';
import 'package:apparule/src/features/profile/presentation/profile_view_model.dart';
import 'package:apparule/src/features/reels/data/media_upload.dart'
    show UploadSource;
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'edit_profile_view_model.g.dart';

/// The C9 edit-profile ViewModel — loads the current account for the
/// form's initial values; [save] persists and re-derives the C9 header;
/// [setAvatar] and [removeAvatar] change the photo at once, apart from Save.
@riverpod
class EditProfileViewModel extends _$EditProfileViewModel {
  @override
  Future<Profile?> build() => ref.watch(profileRepositoryProvider).me();

  /// [country] is the ISO 3166 code the person picked, the account's own,
  /// or for a first city or state the phone's region (the screen resolves
  /// it); a city or state needs one, no fixed one is ever assumed, and a
  /// country alone is a location of its own (payouts ask only for it).
  Future<void> save({
    required String displayName,
    required String bio,
    required String city,
    required String state,
    String? country,
  }) async {
    // D54: an empty display name never persists — the C9 header would
    // render a blank identity line (web "Display name is required"
    // parity; the screen disarms Save, this guards the API).
    if (displayName.trim().isEmpty) {
      throw ArgumentError.value(
        displayName,
        'displayName',
        'Display name is required', // l10n-ok
      );
    }
    final repository = ref.read(profileRepositoryProvider);
    final trimmedCity = city.trim();
    final trimmedState = state.trim();
    final code = country?.trim().toUpperCase() ?? '';
    final cleared = trimmedCity.isEmpty && trimmedState.isEmpty && code.isEmpty;
    if (!cleared && code.isEmpty) {
      throw ArgumentError.value(country, 'country', 'Pick your country');
    }
    await repository.updateMe(
      displayName: displayName.trim(),
      bio: bio.trim(),
      // X-10 tier 1: location stays optional — clearing every field
      // removes it.
      location: cleared
          ? null
          : ProfileLocation(
              city: trimmedCity.isEmpty ? trimmedState : trimmedCity,
              state: trimmedState.isEmpty ? trimmedCity : trimmedState,
              country: code,
            ),
      clearLocation: cleared,
    );
    ref
      ..invalidate(profileViewModelProvider)
      ..invalidate(signedInViewerProvider)
      // Payouts follow the profile's country: a payout screen still open
      // under this one reads its banks again.
      ..invalidate(payoutBanksProvider);
  }

  /// Uploads [photo] and makes it the account photo; [onProgress] gets the
  /// share sent. The form keeps what the person typed: only the account's
  /// photo changes under it, and every screen that shows the account reads
  /// it again.
  Future<void> setAvatar(
    UploadSource photo, {
    void Function(double fraction)? onProgress,
  }) async {
    // The upload outlives the screen that began it.
    final link = ref.keepAlive();
    try {
      final profile = await ref
          .read(profileRepositoryProvider)
          .setAvatar(photo, onProgress: onProgress);
      _photoChanged(profile);
    } finally {
      link.close();
    }
  }

  /// Removes the account photo; the initials show again everywhere.
  Future<void> removeAvatar() async {
    final link = ref.keepAlive();
    try {
      final profile = await ref.read(profileRepositoryProvider).removeAvatar();
      _photoChanged(profile);
    } finally {
      link.close();
    }
  }

  void _photoChanged(Profile profile) {
    if (ref.mounted) state = AsyncData<Profile?>(profile);
    ref
      ..invalidate(profileViewModelProvider)
      ..invalidate(signedInViewerProvider);
  }
}
