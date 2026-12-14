import 'package:apparule/src/features/auth/data/auth_repository.dart';
import 'package:apparule/src/features/body/data/body_repository.dart';
import 'package:apparule/src/features/body/presentation/measure_portrait_view_model.dart';
import 'package:apparule/src/features/body/presentation/your_body_view_model.dart';
import 'package:apparule/src/features/profile/data/profile_repository.dart';
import 'package:apparule/src/features/profile/domain/profile.dart';
import 'package:apparule/src/features/profile/presentation/profile_view_model.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'settings_view_model.g.dart';

/// What a new body choice makes stale: the 3D body Measure, Try On and the
/// Vault draw, Your Body, and the Measure portrait held in memory (a man is
/// never left in the picture dressed for the body he left).
void dropBodyReads(Ref ref) {
  ref.read(measurePortraitCacheProvider).latest = null;
  ref
    ..invalidate(body3dProvider)
    ..invalidate(yourBodyViewModelProvider);
}

/// The B7 settings ViewModel — one account snapshot shared by the root
/// screen and the three sub-screens. Toggles apply optimistically
/// (MI-18: flip the local snapshot, persist, roll back on failure) and
/// the deletion request re-derives every profile surface.
@riverpod
class SettingsViewModel extends _$SettingsViewModel {
  @override
  Future<Profile?> build() => ref.watch(profileRepositoryProvider).me();

  /// A-10: the manual-entry field set — optimistic like the toggles
  /// (MI-18), editable between women/men, never clearable.
  Future<void> setMeasurementTemplate(MeasurementTemplate template) async {
    final current = state.value;
    if (current == null || current.measurementTemplate == template) return;
    state = AsyncData(current.copyWith(measurementTemplate: template));
    try {
      state = AsyncData(
        await ref
            .read(profileRepositoryProvider)
            .setMeasurementTemplate(template),
      );
    } catch (_) {
      state = AsyncData(current);
      rethrow;
    }
  }

  /// R118: the body the 3D models show — optimistic like the toggles (MI-18);
  /// once the server has it, the 3D body is read again so Measure, Try On and
  /// the Vault draw it, and the Measure portrait held in memory is dropped and
  /// asked for again, so a man is never left in the picture dressed for the
  /// body he left. A write that fails changes nothing.
  /// [record] writes the choice even when it is the body already read, so the
  /// account is no longer asked.
  Future<void> setBodyChoice(BodyChoice choice, {bool record = false}) async {
    // The onboarding step saves before anything has read the account.
    final current = state.value ?? await future;
    if (current == null || (!record && current.bodyChoice == choice)) return;
    state = AsyncData(current.copyWith(bodyChoice: choice));
    try {
      state = AsyncData(
        await ref.read(profileRepositoryProvider).setBodyChoice(choice),
      );
    } catch (_) {
      state = AsyncData(current);
      rethrow;
    }
    dropBodyReads(ref);
    ref.invalidate(measurePortraitViewModelProvider);
  }

  Future<void> setNotificationPrefs(NotificationPrefs prefs) async {
    final current = state.value;
    if (current == null) return;
    state = AsyncData(current.copyWith(notificationPrefs: prefs));
    try {
      state = AsyncData(
        await ref.read(profileRepositoryProvider).setNotificationPrefs(prefs),
      );
    } catch (_) {
      state = AsyncData(current);
      rethrow;
    }
  }

  Future<void> setPrivacyPrefs(PrivacyPrefs prefs) async {
    final current = state.value;
    if (current == null) return;
    state = AsyncData(current.copyWith(privacyPrefs: prefs));
    try {
      state = AsyncData(
        await ref.read(profileRepositoryProvider).setPrivacyPrefs(prefs),
      );
    } catch (_) {
      state = AsyncData(current);
      rethrow;
    }
  }

  /// "Download my data" — the export bundle (the screen confirms with
  /// the email-a-link copy per the canvas).
  Future<Map<String, Object?>> exportData() =>
      ref.read(profileRepositoryProvider).exportData();

  /// The armed rung of the danger ladder — only the typed-confirm sheet
  /// calls this.
  ///
  /// The API ends every session with the request ("You will be signed out
  /// everywhere"), so the app signs out here too, whatever else the request
  /// touched; the router then lands on the sign-in screen.
  Future<void> requestDeletion() async {
    final profile = await ref.read(profileRepositoryProvider).requestDeletion();
    try {
      state = AsyncData(profile);
      ref.invalidate(profileViewModelProvider);
    } finally {
      await signOut();
    }
  }

  /// B7 Account & data "Log out" — the router redirect owns navigation
  /// (authSession refresh sends every route to C1).
  Future<void> signOut() => ref.read(authRepositoryProvider).signOut();
}
