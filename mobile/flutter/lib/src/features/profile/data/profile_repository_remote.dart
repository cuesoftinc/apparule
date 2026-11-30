import 'package:apparule/src/features/measurements/domain/measurement_template.dart';
import 'package:apparule/src/features/profile/data/profile_repository.dart';
import 'package:apparule/src/features/profile/domain/profile.dart';
import 'package:dio/dio.dart';

/// Real API implementation of [ProfileRepository] (mobile-implementation.md §1
/// phase 4; api.md §2.1 Account and consent; data-model.md §2 & §4).
///
/// Fronts:
/// - Current account (`GET /api/v1/me`)
/// - Update account (`PATCH /api/v1/me`)
/// - Consent history and acceptance (`GET /api/v1/consent`,
///   `POST /api/v1/consent`)
/// - Data export (`GET /api/v1/me/export`)
/// - Account deletion request (`POST /api/v1/me/deletion`)
class ProfileRepositoryRemote implements ProfileRepository {
  ProfileRepositoryRemote({
    required this.dio,
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  final Dio dio;
  final DateTime Function() _now;

  Profile? _cachedProfile;

  @override
  Future<Profile?> me() async {
    try {
      final response = await dio.get<Map<String, dynamic>>('/api/v1/me');
      final data = response.data;
      if (data == null) return null;
      final profile = _parseProfile(data);
      _cachedProfile = profile;
      return profile;
    } on DioException catch (e) {
      if (e.response?.statusCode == 401 || e.response?.statusCode == 404) {
        _cachedProfile = null;
        return null;
      }
      rethrow;
    }
  }

  @override
  Future<Profile> updateMe({
    String? displayName,
    String? bio,
    ProfileLocation? location,
    bool clearLocation = false,
  }) async {
    final body = <String, dynamic>{};
    if (displayName != null) {
      body['display_name'] = displayName;
    }
    if (bio != null) {
      body['bio'] = bio;
    }
    if (clearLocation) {
      body['profile_location'] = null;
    } else if (location != null) {
      body['profile_location'] = <String, dynamic>{
        'city': location.city,
        'state': location.state,
        'country': location.country,
      };
    }

    final response = await dio.patch<Map<String, dynamic>>(
      '/api/v1/me',
      data: body,
    );
    final data = response.data;
    if (data == null) {
      throw StateError('Empty update response');
    }
    var profile = _parseProfile(data);
    if (bio != null && profile.bio == null) {
      profile = profile.copyWith(bio: bio);
    }
    _cachedProfile = profile;
    return profile;
  }

  @override
  Future<Profile> setMeasurementTemplate(MeasurementTemplate template) async {
    final response = await dio.patch<Map<String, dynamic>>(
      '/api/v1/me',
      data: <String, dynamic>{'measurement_template': template.name},
    );
    final data = response.data;
    if (data == null) {
      throw StateError('Empty template update response');
    }
    var profile = _parseProfile(data);
    if (profile.measurementTemplate == null) {
      profile = profile.copyWith(measurementTemplate: template);
    }
    _cachedProfile = profile;
    return profile;
  }

  @override
  Future<Profile> setNotificationPrefs(NotificationPrefs prefs) async {
    final response = await dio.patch<Map<String, dynamic>>(
      '/api/v1/me',
      data: <String, dynamic>{
        'notification_prefs': <String, dynamic>{
          'quotes': prefs.quotesOrderStatus,
          'order_status': prefs.quotesOrderStatus,
          'social': prefs.likesComments,
          'payouts': true,
        },
      },
    );
    final data = response.data;
    if (data == null) {
      throw StateError('Empty notification prefs update response');
    }
    final profile = _parseProfile(data).copyWith(notificationPrefs: prefs);
    _cachedProfile = profile;
    return profile;
  }

  @override
  Future<Profile> setPrivacyPrefs(PrivacyPrefs prefs) async {
    final response = await dio.patch<Map<String, dynamic>>(
      '/api/v1/me',
      data: <String, dynamic>{
        'privacy_prefs': <String, dynamic>{
          'ai_processing': prefs.aiProcessing,
          'nearby_recommendations': prefs.nearbyRecommendations,
        },
      },
    );
    final data = response.data;
    if (data == null) {
      throw StateError('Empty privacy prefs update response');
    }
    final profile = _parseProfile(data).copyWith(privacyPrefs: prefs);
    _cachedProfile = profile;
    return profile;
  }

  @override
  Future<Map<String, Object?>> exportData() async {
    final response = await dio.get<Map<String, dynamic>>('/api/v1/me/export');
    return response.data?.cast<String, Object?>() ?? <String, Object?>{};
  }

  @override
  Future<Profile> requestDeletion() async {
    final response = await dio.post<Map<String, dynamic>>(
      '/api/v1/me/deletion',
    );
    final data = response.data;
    if (data == null) {
      throw StateError('Empty deletion response');
    }
    final profile = _parseProfile(data).copyWith(deletionPending: true);
    _cachedProfile = profile;
    return profile;
  }

  /// Consent records ledger (`GET /api/v1/consent`).
  Future<List<ConsentRecord>> consent() async {
    final response = await dio.get<List<dynamic>>('/api/v1/consent');
    final data = response.data ?? const <dynamic>[];
    return <ConsentRecord>[
      for (final item in data)
        if (item is Map<String, dynamic>) _parseConsentRecord(item),
    ];
  }

  /// Record consent acceptance (`POST /api/v1/consent`).
  Future<ConsentRecord> recordConsent({
    required String document,
    required String version,
  }) async {
    final response = await dio.post<Map<String, dynamic>>(
      '/api/v1/consent',
      data: <String, dynamic>{'document': document, 'version': version},
    );
    final data = response.data;
    if (data == null) {
      throw StateError('Empty consent record response');
    }
    return _parseConsentRecord(data);
  }

  ConsentRecord _parseConsentRecord(Map<String, dynamic> json) {
    return ConsentRecord(
      document: json['document'] as String? ?? '',
      version: json['version'] as String? ?? '',
      acceptedAt: switch (json['accepted_at']) {
        final String s => DateTime.tryParse(s) ?? _now(),
        _ => _now(),
      },
    );
  }

  Profile _parseProfile(Map<String, dynamic> json) {
    return Profile(
      id: json['id'] as String? ?? '',
      username: json['username'] as String? ?? '',
      displayName:
          json['display_name'] as String? ?? json['username'] as String? ?? '',
      email: json['email'] as String? ?? '',
      bio: json['bio'] as String? ?? _cachedProfile?.bio,
      avatarUrl: json['avatar_url'] as String?,
      location: switch (json['profile_location']) {
        final Map<String, dynamic> loc => ProfileLocation(
          city: loc['city'] as String? ?? '',
          state: loc['state'] as String? ?? '',
          country: loc['country'] as String? ?? '',
        ),
        _ => null,
      },
      notificationPrefs: _parseNotificationPrefs(
        json['notification_prefs'] as Map<String, dynamic>?,
      ),
      privacyPrefs: switch (json['privacy_prefs']) {
        final Map<String, dynamic> p => PrivacyPrefs(
          aiProcessing: p['ai_processing'] as bool? ?? true,
          nearbyRecommendations: p['nearby_recommendations'] as bool? ?? true,
        ),
        _ => _cachedProfile?.privacyPrefs ?? const PrivacyPrefs(),
      },
      consent: <ConsentRecord>[
        for (final item
            in (json['consent'] as List<dynamic>? ?? const <dynamic>[]))
          if (item is Map<String, dynamic>) _parseConsentRecord(item),
      ],
      deletionPending:
          json['deletion_state'] == 'deletion_pending' ||
          (json['deletion_pending'] as bool? ?? false),
      measurementTemplate: switch (json['measurement_template']) {
        'women' => MeasurementTemplate.women,
        'men' => MeasurementTemplate.men,
        _ => _cachedProfile?.measurementTemplate,
      },
    );
  }

  NotificationPrefs _parseNotificationPrefs(Map<String, dynamic>? json) {
    if (json == null) {
      return _cachedProfile?.notificationPrefs ?? const NotificationPrefs();
    }
    final quotes = json['quotes'] as bool?;
    final orderStatus = json['order_status'] as bool?;
    final social = json['social'] as bool?;

    final quotesOrderStatus =
        json['quotes_order_status'] as bool? ??
        (quotes != null || orderStatus != null
            ? (quotes ?? true) && (orderStatus ?? true)
            : true);

    return NotificationPrefs(
      quotesOrderStatus: quotesOrderStatus,
      newRequests: json['new_requests'] as bool? ?? social ?? true,
      likesComments: json['likes_comments'] as bool? ?? social ?? true,
      newFollowers: json['new_followers'] as bool? ?? false,
      freshOutfits: json['fresh_outfits'] as bool? ?? true,
      freshnessReminders: json['freshness_reminders'] as bool? ?? true,
      emailDigest: json['email_digest'] as bool? ?? false,
    );
  }
}
