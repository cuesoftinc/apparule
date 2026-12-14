import 'package:apparule/src/core/data/api_errors.dart';
import 'package:apparule/src/core/data/fail_next_seam.dart';
import 'package:apparule/src/core/data/seed_json.dart';
import 'package:apparule/src/core/sample/sample_people.dart';
import 'package:apparule/src/features/profile/data/profile_repository.dart';
import 'package:apparule/src/features/profile/domain/profile.dart';
import 'package:apparule/src/features/reels/data/media_upload.dart'
    show UploadSource;
import 'package:flutter/services.dart';

/// Seed-backed fake (mobile-implementation.md §6): the me.json account
/// fields (web `Account` entity parity — email, bio, prefs, consent
/// ledger), with real mutations: edits, pref toggles, and the deletion
/// request all persist for the provider's keepAlive lifetime, so the B7
/// banner state survives navigation the way the web mock's PATCH does.
class ProfileRepositoryFake with FailNextSeam implements ProfileRepository {
  ProfileRepositoryFake({
    AssetBundle? bundle,
    DateTime Function()? now,
    this.viewer,
    this.teen = false,
  })
    // Instance-scoped bundle, never the global rootBundle — its string
    // cache pins futures to the zone that first loaded them, which
    // deadlocks later widget tests (C6 wave finding).
    : _bundle = bundle ?? PlatformAssetBundle(),
       _now = now ?? DateTime.now;

  /// The signed-in sample person (the TEST_MODE persona). When it is not
  /// the seed account, the account keeps the seed's settings and takes the
  /// person's own name, avatar, bio and city, so the designer persona's own
  /// profile is the designer's, not the shopper's.
  final String? viewer;

  /// Makes the account a 13 to 17 one (tests and previews), whatever the
  /// seed says.
  final bool teen;

  static const String _meAsset = 'assets/seed/dev/me.json';

  final AssetBundle _bundle;
  final DateTime Function() _now;

  /// The one in-flight load — concurrent first callers (two providers
  /// watching one keepAlive fake) must all await the SAME parse instead
  /// of the second reading half-loaded state; once loaded, callers get
  /// a fresh completed future built in THEIR zone, so a fake
  /// pre-arranged inside `tester.runAsync` never hands the FakeAsync
  /// test zone a future pinned to another zone (both are profile-wave
  /// findings — the same trap as the C6 rootBundle string cache).
  bool _loaded = false;
  Future<void>? _loading;
  Profile? _me;

  Future<void> _ensureLoaded() {
    if (_loaded) return Future<void>.value();
    return _loading ??= () async {
      await _load();
      _loaded = true;
    }();
  }

  Future<void> _load() async {
    final now = _now();
    if (await loadSeedJson(_bundle, _meAsset) case final me?) {
      _me = Profile(
        id: me['id'] as String,
        username: me['username'] as String,
        displayName: me['display_name'] as String,
        email: me['email'] as String? ?? '',
        bio: me['bio'] as String?,
        avatarUrl: me['avatar_url'] as String?,
        location: switch (me['profile_location']) {
          final Map<String, dynamic> location => ProfileLocation(
            city: location['city'] as String,
            state: location['state'] as String,
            country: location['country'] as String,
          ),
          _ => null,
        },
        notificationPrefs: switch (me['notification_prefs']) {
          final Map<String, dynamic> prefs => NotificationPrefs(
            quotesOrderStatus: prefs['quotes_order_status'] as bool? ?? true,
            newRequests: prefs['new_requests'] as bool? ?? true,
            likesComments: prefs['likes_comments'] as bool? ?? true,
            newFollowers: prefs['new_followers'] as bool? ?? false,
            freshOutfits: prefs['fresh_outfits'] as bool? ?? true,
            freshnessReminders: prefs['freshness_reminders'] as bool? ?? true,
            emailDigest: prefs['email_digest'] as bool? ?? false,
          ),
          _ => const NotificationPrefs(),
        },
        // A-10: the seed carries the template (web seed parity — temi is
        // "women"); tests override to null to reach the chooser.
        measurementTemplate: switch (me['measurement_template']) {
          'women' => MeasurementTemplate.women,
          'men' => MeasurementTemplate.men,
          _ => null,
        },
        privacyPrefs: switch (me['privacy_prefs']) {
          final Map<String, dynamic> prefs => PrivacyPrefs(
            nearbyRecommendations:
                prefs['nearby_recommendations'] as bool? ?? true,
            modelTraining: prefs['model_training'] as bool? ?? false,
            shareLinks: prefs['share_links'] as bool? ?? false,
            appearOnGuestLists: prefs['appear_on_guest_lists'] as bool? ?? true,
          ),
          _ => const PrivacyPrefs(),
        },
        consent: <ConsentRecord>[
          for (final entry
              in (me['consent'] as List<dynamic>? ?? const <dynamic>[]))
            ConsentRecord(
              document: (entry as Map<String, dynamic>)['document'] as String,
              version: entry['version'] as String,
              acceptedAt: seedDaysAgo(now, entry['accepted_days_ago'] as num),
            ),
        ],
        deletionPending: me['deletion_state'] == 'deletion_pending',
        signInMethod: SignInMethod.fromWire(me['sign_in_method']),
        bodyChoice: BodyChoice.fromWire(me['body_choice']),
        isTeen: teen || me['age_band'] == '13_17',
      );
      final seeded = _me!;
      final viewer = this.viewer;
      if (viewer != null && viewer != seeded.username) {
        final person = sampleOf(viewer);
        _me = seeded.copyWith(
          id: person.username,
          username: person.username,
          displayName: person.displayName,
          email: '${person.username}@example.com',
          bio: person.bio,
          avatarUrl: '/social/avatars/${person.username}.jpg',
          location: seeded.location?.copyWith(city: person.city),
          measurementTemplate: person.isDesigner
              ? null
              : seeded.measurementTemplate,
        );
      }
    }
  }

  Profile get _loadedMe {
    final me = _me;
    if (me == null) throw StateError('No signed-in profile seeded');
    return me;
  }

  @override
  Future<Profile?> me() async {
    await _ensureLoaded();
    return _me;
  }

  @override
  Future<Profile> updateMe({
    String? displayName,
    String? bio,
    ProfileLocation? location,
    bool clearLocation = false,
  }) async {
    await _ensureLoaded();
    maybeFailNext();
    final me = _loadedMe;
    _me = me.copyWith(
      displayName: displayName ?? me.displayName,
      bio: bio ?? me.bio,
      location: clearLocation ? null : (location ?? me.location),
    );
    return _loadedMe;
  }

  /// Whether the person has set or removed the photo since the seed: the
  /// signed-in viewer follows the account only from then on.
  bool avatarChanged = false;

  /// The photo is the picked file itself: the fake has no upload service, so
  /// the account's `avatarUrl` is the file's path, which `seedMediaImage`
  /// draws like any device file.
  @override
  Future<Profile> setAvatar(
    UploadSource photo, {
    void Function(double fraction)? onProgress,
  }) async {
    await _ensureLoaded();
    maybeFailNext();
    onProgress?.call(1);
    avatarChanged = true;
    _me = _loadedMe.copyWith(avatarUrl: photo.path);
    return _loadedMe;
  }

  @override
  Future<Profile> removeAvatar() async {
    await _ensureLoaded();
    maybeFailNext();
    avatarChanged = true;
    _me = _loadedMe.copyWith(avatarUrl: null);
    return _loadedMe;
  }

  @override
  Future<Profile> setMeasurementTemplate(MeasurementTemplate template) async {
    await _ensureLoaded();
    maybeFailNext();
    _me = _loadedMe.copyWith(measurementTemplate: template);
    return _loadedMe;
  }

  @override
  Future<Profile> setBodyChoice(BodyChoice choice) async {
    await _ensureLoaded();
    maybeFailNext();
    _me = _loadedMe.copyWith(bodyChoice: choice);
    return _loadedMe;
  }

  /// Whether the onboarding body step was skipped; the body is left as read.
  bool bodyStepSkipped = false;

  @override
  Future<void> skipBodyStep() async {
    await _ensureLoaded();
    maybeFailNext();
    bodyStepSkipped = true;
  }

  /// The length unit last saved on the account; null until one is.
  String? measurementUnit_;

  @override
  Future<String?> measurementUnit() async => measurementUnit_;

  @override
  Future<void> setMeasurementUnit(String unit) async {
    maybeFailNext();
    measurementUnit_ = unit;
  }

  /// The language last saved on the account; null until one is.
  String? language;

  @override
  Future<void> setLanguage(String code) async {
    maybeFailNext();
    language = code;
  }

  @override
  Future<Profile> setNotificationPrefs(NotificationPrefs prefs) async {
    await _ensureLoaded();
    maybeFailNext();
    _me = _loadedMe.copyWith(notificationPrefs: prefs);
    return _loadedMe;
  }

  @override
  Future<Profile> setPrivacyPrefs(PrivacyPrefs prefs) async {
    await _ensureLoaded();
    maybeFailNext();
    final before = _loadedMe;
    // A 13 to 17 account can never grant the model-training opt-in.
    if (before.isTeen && prefs.modelTraining) {
      throw ApiFailure(
        'Model training is not available to 13 to 17 accounts',
        status: 403,
        code: 'model_training_unavailable',
      );
    }
    // A change of the model-training opt-in is a new consent record; the
    // latest decision wins (the API's rule).
    final trainingChanged =
        prefs.modelTraining != before.privacyPrefs.modelTraining;
    _me = before.copyWith(
      privacyPrefs: prefs,
      consent: trainingChanged
          ? <ConsentRecord>[
              for (final record in before.consent)
                if (record.document != 'model_training') record,
              ConsentRecord(
                document: 'model_training',
                version: '1',
                acceptedAt: _now(),
              ),
            ]
          : before.consent,
    );
    return _loadedMe;
  }

  @override
  Future<Map<String, Object?>> exportData() async {
    await _ensureLoaded();
    maybeFailNext();
    final me = _loadedMe;
    // The web mock's export shape in miniature: the account block plus
    // the §6 domain seeds the real export would bundle (the fake keeps
    // it honest without cross-referencing sibling repositories).
    return <String, Object?>{
      'account': <String, Object?>{
        'id': me.id,
        'username': me.username,
        'display_name': me.displayName,
        'email': me.email,
        'bio': me.bio,
        'profile_location': switch (me.location) {
          final location? => <String, Object?>{
            'city': location.city,
            'state': location.state,
            'country': location.country,
          },
          _ => null,
        },
      },
      'consent': <Object?>[
        for (final record in me.consent)
          <String, Object?>{
            'document': record.document,
            'version': record.version,
            'accepted_at': record.acceptedAt.toIso8601String(),
          },
      ],
      'generated_at': _now().toIso8601String(),
    };
  }

  @override
  Future<Profile> requestDeletion() async {
    await _ensureLoaded();
    maybeFailNext();
    _me = _loadedMe.copyWith(deletionPending: true);
    return _loadedMe;
  }
}
