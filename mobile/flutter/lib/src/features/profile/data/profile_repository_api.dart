import 'package:apparule/src/core/data/api_errors.dart';
import 'package:apparule/src/features/profile/data/profile_repository.dart';
import 'package:apparule/src/features/profile/domain/profile.dart';
import 'package:apparule/src/features/reels/data/media_upload.dart';
import 'package:dio/dio.dart';

/// The real account repository over `/api/v1`:
///
///   `GET`/`PATCH /me` (identity, bio, location, template, notification
///   flags),
///   `GET /me/export`, `POST /me/deletion`.
///
/// The photo goes up as an `avatar` ticket (`POST /media/tickets`), and
/// `PATCH /me` with its `avatar_media_id` (null removes it) answers the
/// account with the new signed `avatar_url`.
///
/// Every switch of Settings is saved on the account: `notification_prefs`
/// carries the seven notification switches (quotes and order_status follow
/// quotesOrderStatus, social follows likesComments, payouts is kept as read)
/// and `privacy_prefs` the two privacy switches.
class ProfileRepositoryApi implements ProfileRepository {
  ProfileRepositoryApi({required this._dio, MediaUploader? uploader})
    : _uploader = uploader ?? MediaUploader(_dio);

  final Dio _dio;
  final MediaUploader _uploader;

  bool _payouts = true;

  @override
  Future<Profile?> me() async {
    try {
      final response = await _dio.get<Map<String, dynamic>>('/api/v1/me');
      return _profile(response.data!);
    } on DioException catch (error) {
      final status = error.response?.statusCode;
      if (status == 401 || status == 404) return null;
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
    final body = <String, Object?>{
      'display_name': ?displayName,
      'bio': ?bio,
      if (clearLocation)
        'profile_location': null
      else if (location != null)
        'profile_location': <String, String>{
          'city': location.city,
          'state': location.state,
          'country': location.country,
        },
    };
    return _patch(body);
  }

  @override
  Future<Profile> setAvatar(
    UploadSource photo, {
    void Function(double fraction)? onProgress,
  }) async {
    final mediaId = await _uploader.upload(
      photo,
      kind: 'avatar',
      onProgress: onProgress,
    );
    return mapApiErrors(
      () => _patch(<String, Object?>{'avatar_media_id': mediaId}),
    );
  }

  @override
  Future<Profile> removeAvatar() =>
      mapApiErrors(() => _patch(<String, Object?>{'avatar_media_id': null}));

  @override
  Future<Profile> setMeasurementTemplate(MeasurementTemplate template) =>
      _patch(<String, Object?>{'measurement_template': template.name});

  @override
  Future<Profile> setBodyChoice(BodyChoice choice) =>
      _patch(<String, Object?>{'body_choice': choice.name});

  @override
  Future<void> skipBodyStep() =>
      _patch(<String, Object?>{'body_step_skipped': true});

  @override
  Future<String?> measurementUnit() async {
    final response = await _dio.get<Map<String, dynamic>>('/api/v1/me');
    final unit = response.data?['measurement_unit'];
    return unit == 'cm' || unit == 'in' ? unit as String : null;
  }

  @override
  Future<void> setMeasurementUnit(String unit) async {
    await _patch(<String, Object?>{'measurement_unit': unit});
  }

  @override
  Future<void> setLanguage(String code) async {
    try {
      await _dio.patch<Object>(
        '/api/v1/me/language',
        data: <String, Object?>{'language': code},
      );
    } on DioException catch (error) {
      // Signed out: the pick stays on this device and goes up at sign-in.
      if (error.response?.statusCode == 401) return;
      rethrow;
    }
  }

  @override
  Future<Profile> setNotificationPrefs(NotificationPrefs prefs) =>
      _patch(<String, Object?>{
        'notification_prefs': <String, bool>{
          'quotes': prefs.quotesOrderStatus,
          'order_status': prefs.quotesOrderStatus,
          'social': prefs.likesComments,
          'payouts': _payouts,
          'new_requests': prefs.newRequests,
          'new_followers': prefs.newFollowers,
          'fresh_outfits': prefs.freshOutfits,
          'freshness_reminders': prefs.freshnessReminders,
          'email_digest': prefs.emailDigest,
        },
      });

  @override
  Future<Profile> setPrivacyPrefs(PrivacyPrefs prefs) =>
      _patch(<String, Object?>{
        'privacy_prefs': <String, bool>{
          'nearby_recommendations': prefs.nearbyRecommendations,
          'model_training': prefs.modelTraining,
          'share_links': prefs.shareLinks,
          'appear_on_guest_lists': prefs.appearOnGuestLists,
        },
      });

  @override
  Future<Map<String, Object?>> exportData() async {
    final response = await _dio.get<Map<String, dynamic>>('/api/v1/me/export');
    return Map<String, Object?>.from(response.data!);
  }

  @override
  Future<Profile> requestDeletion() async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/api/v1/me/deletion',
    );
    return _profile(response.data!);
  }

  Future<Profile> _patch(Map<String, Object?> body) async {
    if (body.isEmpty) {
      final profile = await me();
      if (profile == null) throw StateError('No signed-in profile');
      return profile;
    }
    final response = await _dio.patch<Map<String, dynamic>>(
      '/api/v1/me',
      data: body,
    );
    return _profile(response.data!);
  }

  Profile _profile(Map<String, dynamic> json) {
    final prefs = json['notification_prefs'] as Map<String, dynamic>?;
    final privacy = json['privacy_prefs'] as Map<String, dynamic>?;
    final location = json['profile_location'] as Map<String, dynamic>?;
    final template = json['measurement_template'] as String?;
    if (prefs != null) _payouts = prefs['payouts'] as bool? ?? _payouts;
    const defaults = NotificationPrefs();
    return Profile(
      id: json['id'] as String,
      username: json['username'] as String,
      displayName: json['display_name'] as String,
      email: json['email'] as String? ?? '',
      bio: switch (json['bio']) {
        final String bio when bio.isNotEmpty => bio,
        _ => null,
      },
      avatarUrl: json['avatar_url'] as String?,
      location: location == null
          ? null
          : ProfileLocation(
              city: location['city'] as String,
              state: location['state'] as String,
              country: location['country'] as String,
            ),
      notificationPrefs: prefs == null
          ? defaults
          : NotificationPrefs(
              quotesOrderStatus:
                  (prefs['quotes'] as bool? ?? true) &&
                  (prefs['order_status'] as bool? ?? true),
              likesComments: prefs['social'] as bool? ?? true,
              newRequests: prefs['new_requests'] as bool? ?? true,
              newFollowers: prefs['new_followers'] as bool? ?? true,
              freshOutfits: prefs['fresh_outfits'] as bool? ?? true,
              freshnessReminders: prefs['freshness_reminders'] as bool? ?? true,
              emailDigest: prefs['email_digest'] as bool? ?? false,
            ),
      privacyPrefs: privacy == null
          ? const PrivacyPrefs()
          : PrivacyPrefs(
              nearbyRecommendations:
                  privacy['nearby_recommendations'] as bool? ?? true,
              modelTraining: privacy['model_training'] as bool? ?? false,
              shareLinks: privacy['share_links'] as bool? ?? false,
              appearOnGuestLists:
                  privacy['appear_on_guest_lists'] as bool? ?? true,
            ),
      consent: <ConsentRecord>[
        for (final record in json['consent'] as List<dynamic>? ?? <dynamic>[])
          ConsentRecord(
            document: (record as Map<String, dynamic>)['document'] as String,
            version: record['version'] as String,
            acceptedAt: DateTime.parse(record['accepted_at'] as String),
          ),
      ],
      deletionPending: json['deletion_state'] == 'deletion_pending',
      signInMethod: SignInMethod.fromWire(json['sign_in_method']),
      bodyChoice: BodyChoice.fromWire(json['body_choice']),
      isTeen: json['age_band'] == '13_17',
      measurementTemplate: template == null
          ? null
          : MeasurementTemplate.values.asNameMap()[template],
    );
  }
}
