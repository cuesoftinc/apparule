import 'package:apparule/src/core/data/persistence_service.dart';

/// Hermetic [PersistenceService] for tests: the secure-storage session
/// slot becomes an in-memory field (no platform plugin in widget tests),
/// while the SharedPreferences-backed flags inherit the real
/// implementation over `SharedPreferences.setMockInitialValues`.
///
/// Reusing one instance across two `pump`ed apps simulates a relaunch
/// with persistence intact (the boot-flow suite's cold-start scenarios).
class InMemoryPersistenceService extends PersistenceService {
  /// The persisted session marker — exposed for write/purge assertions.
  String? sessionToken;

  /// The seed-fake engagement overlay slots — in-memory fields so the
  /// default `PostRepositoryFake` (which binds the persistence seam via
  /// di.dart) never touches SharedPreferences in tests that don't mock
  /// it. Reusing one instance across two pumps simulates the restart the
  /// engagement-persistence contract test asserts.
  List<String>? fakeLikedPostIds;
  List<String>? fakeSavedPostIds;
  List<String>? fakeFollows;

  /// The C3 recent-searches slot — in-memory for the same reason.
  List<String> recentSearches = <String>[];

  /// Whether a camera asked for photo access, in memory.
  bool cameraPhotoAsked = false;

  @override
  Future<bool> readCameraPhotoAccessAsked() async => cameraPhotoAsked;

  @override
  Future<void> writeCameraPhotoAccessAsked() async => cameraPhotoAsked = true;

  @override
  Future<String?> readSessionToken() async => sessionToken;

  @override
  Future<void> writeSessionToken(String token) async => sessionToken = token;

  /// The account kept beside the token, in memory.
  String? keptSession;

  @override
  Future<String?> readKeptSession() async => keptSession;

  @override
  Future<void> writeKeptSession(String json) async => keptSession = json;

  /// The capture draft's secure-storage parts, in memory.
  ({String? meta, String? front, String? side}) captureDraft = (
    meta: null,
    front: null,
    side: null,
  );

  /// The request stepper's draft, in memory.
  String? requestDraft;

  @override
  Future<void> clearSessionToken() async {
    sessionToken = null;
    keptSession = null;
    await clearCaptureDraft();
    await clearRequestDraft();
  }

  @override
  Future<String?> readRequestDraft() async => requestDraft;

  @override
  Future<void> writeRequestDraft(String json) async => requestDraft = json;

  @override
  Future<void> clearRequestDraft() async => requestDraft = null;

  @override
  Future<({String? meta, String? front, String? side})>
  readCaptureDraft() async => captureDraft;

  @override
  Future<void> writeCaptureDraft({
    required String meta,
    String? front,
    String? side,
  }) async => captureDraft = (meta: meta, front: front, side: side);

  @override
  Future<void> clearCaptureDraft() async =>
      captureDraft = (meta: null, front: null, side: null);

  @override
  Future<List<String>> readRecentSearches() async => recentSearches;

  @override
  Future<void> writeRecentSearches(List<String> terms) async =>
      recentSearches = terms;

  @override
  Future<({List<String>? liked, List<String>? saved, List<String>? follows})>
  readFakeEngagement() async =>
      (liked: fakeLikedPostIds, saved: fakeSavedPostIds, follows: fakeFollows);

  @override
  Future<void> writeFakeLikedPostIds(List<String> ids) async =>
      fakeLikedPostIds = ids;

  @override
  Future<void> writeFakeSavedPostIds(List<String> ids) async =>
      fakeSavedPostIds = ids;

  @override
  Future<void> writeFakeFollows(List<String> usernames) async =>
      fakeFollows = usernames;
}
