import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:shared_preferences/shared_preferences.dart';

part 'persistence_service.g.dart';

/// Stateless persistence wrapper (mobile-implementation.md §3 services).
///
/// Session tokens live in [FlutterSecureStorage] — never SharedPreferences
/// (§9; the legacy PII-as-session pattern was retired, never migrated —
/// CV-2). SharedPreferences carries only non-secret UI flags: the theme
/// preference (§11 REWRITE of `persistence.dart`), the height unit and the C6
/// guide-completion flag (§10 — the guide turns skippable once completed).
/// The capture draft (photos not yet measured, flows/vault.md §1) is body
/// data, so it lives in secure storage beside the token and goes with it.
class PersistenceService {
  PersistenceService({FlutterSecureStorage? secureStorage})
    : _secureStorage = secureStorage ?? const FlutterSecureStorage();

  final FlutterSecureStorage _secureStorage;

  static const String _sessionTokenKey = 'session_token';
  static const String _keptSessionKey = 'kept_session';
  static const String _captureDraftKey = 'capture_draft';
  static const String _captureDraftFrontKey = 'capture_draft_front';
  static const String _captureDraftSideKey = 'capture_draft_side';
  static const String _requestDraftKey = 'request_draft';
  static const String _themeModeKey = 'theme_mode';
  static const String _languageKey = 'language';
  static const String _heightUnitKey = 'height_unit';
  static const String _captureGuideSeenKey = 'capture_guide_seen';
  static const String _onboardingSeenKey = 'onboarding_seen';
  static const String _cameraPhotoAskedKey = 'camera_photo_access_asked';
  static const String _storyPhotoAskedKey = 'story_photo_access_asked';
  static const String _firstSaveToastKey = 'first_save_toast_shown';
  static const String _recentSearchesKey = 'explore_recent_searches';
  static const String _fakeLikedPostIdsKey = 'fake_liked_post_ids';
  static const String _fakeSavedPostIdsKey = 'fake_saved_post_ids';
  static const String _fakeFollowsKey = 'fake_follows';
  static const String _pushDeclinedKey = 'push_permission_declined';
  static const String _parentClearedKey = 'parent_consent_cleared_uid';

  Future<String?> readSessionToken() =>
      _secureStorage.read(key: _sessionTokenKey);

  Future<void> writeSessionToken(String token) =>
      _secureStorage.write(key: _sessionTokenKey, value: token);

  /// The account the token last read back (JSON), kept beside it so a
  /// relaunch opens on it while the token is checked again; it goes with the
  /// token.
  Future<String?> readKeptSession() =>
      _secureStorage.read(key: _keptSessionKey);

  Future<void> writeKeptSession(String json) =>
      _secureStorage.write(key: _keptSessionKey, value: json);

  /// Signing out (every caller, online or not) also drops the capture
  /// draft, so one account's photos never reach the next.
  Future<void> clearSessionToken() async {
    await _secureStorage.delete(key: _sessionTokenKey);
    await _secureStorage.delete(key: _keptSessionKey);
    await clearCaptureDraft();
    await clearRequestDraft();
  }

  /// The capture draft's parts: its details as JSON and each photo as
  /// base64, in the platform keystore (Keychain, Android Keystore).
  Future<({String? meta, String? front, String? side})>
  readCaptureDraft() async => (
    meta: await _secureStorage.read(key: _captureDraftKey),
    front: await _secureStorage.read(key: _captureDraftFrontKey),
    side: await _secureStorage.read(key: _captureDraftSideKey),
  );

  Future<void> writeCaptureDraft({
    required String meta,
    String? front,
    String? side,
  }) async {
    Future<void> put(String key, String? value) => value == null
        ? _secureStorage.delete(key: key)
        : _secureStorage.write(key: key, value: value);
    await put(_captureDraftFrontKey, front);
    await put(_captureDraftSideKey, side);
    await put(_captureDraftKey, meta);
  }

  Future<void> clearCaptureDraft() async {
    await _secureStorage.delete(key: _captureDraftKey);
    await _secureStorage.delete(key: _captureDraftFrontKey);
    await _secureStorage.delete(key: _captureDraftSideKey);
  }

  /// The request stepper's draft as JSON (the notes and the delivery address
  /// are personal, so it lives in secure storage and goes with the token).
  Future<String?> readRequestDraft() =>
      _secureStorage.read(key: _requestDraftKey);

  Future<void> writeRequestDraft(String json) =>
      _secureStorage.write(key: _requestDraftKey, value: json);

  Future<void> clearRequestDraft() =>
      _secureStorage.delete(key: _requestDraftKey);

  /// Persisted theme preference: `light` / `dark` / `system`; null (never
  /// set) also reads as follow-system.
  Future<String?> readThemeMode() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_themeModeKey);
  }

  Future<void> writeThemeMode(String mode) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_themeModeKey, mode);
  }

  /// The language the person picked in Settings (`en`, `fr`, `pt`, `sw`,
  /// `ar`); null until a pick, so the device language decides.
  Future<String?> readLanguage() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_languageKey);
  }

  /// Stores the picked language; null goes back to the device language.
  Future<void> writeLanguage(String? code) async {
    final prefs = await SharedPreferences.getInstance();
    if (code == null) {
      await prefs.remove(_languageKey);
    } else {
      await prefs.setString(_languageKey, code);
    }
  }

  /// The last height unit the person picked (`ftIn` or `cm`); null until
  /// the first explicit pick, so the phone region decides.
  Future<String?> readHeightUnit() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_heightUnitKey);
  }

  Future<void> writeHeightUnit(String unit) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_heightUnitKey, unit);
  }

  /// Whether the C6 instructional guide has been completed once
  /// (mobile-implementation.md §10: the ➕ entry then goes straight to
  /// capture, and re-entered guides grow a Skip).
  Future<bool> readCaptureGuideSeen() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_captureGuideSeenKey) ?? false;
  }

  Future<void> writeCaptureGuideSeen() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_captureGuideSeenKey, true);
  }

  /// Whether the first-run onboarding (C36) has been left once — Skip or
  /// Get Started on any install; the router sends a signed-out first
  /// launch to it until this flips.
  Future<bool> readOnboardingSeen() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_onboardingSeenKey) ?? false;
  }

  Future<void> writeOnboardingSeen() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_onboardingSeenKey, true);
  }

  /// Whether the MI-3 first-save toast has ever shown ("Saved to your
  /// looks" — once per install, the web `first-save.ts` localStorage
  /// gate's mobile sibling; saved state itself lives in the repository).
  Future<bool> readFirstSaveToastShown() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_firstSaveToastKey) ?? false;
  }

  Future<void> writeFirstSaveToastShown() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_firstSaveToastKey, true);
  }

  /// Whether a camera has asked for photo-library access once; the Story
  /// and Reel cameras share the one ask. Reads the earlier Story-only key
  /// too, so anyone already asked is not asked again.
  Future<bool> readCameraPhotoAccessAsked() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_cameraPhotoAskedKey) ??
        prefs.getBool(_storyPhotoAskedKey) ??
        false;
  }

  Future<void> writeCameraPhotoAccessAsked() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_cameraPhotoAskedKey, true);
  }

  /// Whether the person said no to the notification prompt; the launch then
  /// never asks again.
  Future<bool> readPushDeclined() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_pushDeclinedKey) ?? false;
  }

  Future<void> writePushDeclined() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_pushDeclinedKey, true);
  }

  /// The C3 recent-searches list, newest first, capped at 5 by the
  /// writer (web `apparule.explore.recent` localStorage parity — a local
  /// view preference, never server state).
  Future<List<String>> readRecentSearches() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getStringList(_recentSearchesKey) ?? const <String>[];
  }

  Future<void> writeRecentSearches(List<String> terms) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_recentSearchesKey, terms);
  }

  /// The account this device last read as needing no parent approval (18 or
  /// older, or approved); null when none. While a cold start has not read
  /// the approval yet, only this account goes into the app: any other is
  /// held on Parent Approval until the read lands (the hold fails closed).
  Future<String?> readParentClearedUid() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_parentClearedKey);
  }

  Future<void> writeParentClearedUid(String? uid) async {
    final prefs = await SharedPreferences.getInstance();
    if (uid == null) {
      await prefs.remove(_parentClearedKey);
    } else {
      await prefs.setString(_parentClearedKey, uid);
    }
  }

  // -- seed-fake engagement overlay (CLASS 1, D01's restart half) ------------
  //
  // Until the API wave lands `*Remote`, engagement truth lives in
  // `PostRepositoryFake` — these slots persist the viewer's like/save
  // sets and follow list so a restart re-derives the same feed the
  // session mutated. Null (never written) = seed defaults.

  /// The persisted engagement overlay: each list is null until the first
  /// mutation of its set persists it.
  Future<({List<String>? liked, List<String>? saved, List<String>? follows})>
  readFakeEngagement() async {
    final prefs = await SharedPreferences.getInstance();
    return (
      liked: prefs.getStringList(_fakeLikedPostIdsKey),
      saved: prefs.getStringList(_fakeSavedPostIdsKey),
      follows: prefs.getStringList(_fakeFollowsKey),
    );
  }

  Future<void> writeFakeLikedPostIds(List<String> ids) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_fakeLikedPostIdsKey, ids);
  }

  Future<void> writeFakeSavedPostIds(List<String> ids) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_fakeSavedPostIdsKey, ids);
  }

  Future<void> writeFakeFollows(List<String> usernames) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_fakeFollowsKey, usernames);
  }
}

@Riverpod(keepAlive: true)
PersistenceService persistenceService(Ref ref) => PersistenceService();
