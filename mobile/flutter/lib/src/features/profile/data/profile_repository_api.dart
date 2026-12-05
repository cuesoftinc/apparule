import 'package:apparule/src/features/profile/data/profile_repository.dart';
import 'package:apparule/src/features/profile/domain/profile.dart';
import 'package:dio/dio.dart';

/// The real account repository over `/api/v1`:
///
///   `GET`/`PATCH /me` (identity, bio, location, template, notification
///   flags),
///   `GET /me/export`, `POST /me/deletion`.
///
/// The API has no field for the privacy switches or the
/// newRequests/newFollowers/freshOutfits/freshnessReminders/emailDigest
/// switches, so those live in memory for the session. The API's four
/// notification flags map onto the app's switches: quotes and order_status
/// follow quotesOrderStatus, social follows likesComments, payouts is kept
/// as read.
class ProfileRepositoryApi implements ProfileRepository {
  ProfileRepositoryApi({required this._dio});

  final Dio _dio;

  NotificationPrefs _localPrefs = const NotificationPrefs();
  PrivacyPrefs _privacy = const PrivacyPrefs();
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
  Future<Profile> setMeasurementTemplate(MeasurementTemplate template) =>
      _patch(<String, Object?>{'measurement_template': template.name});

  @override
  Future<Profile> setNotificationPrefs(NotificationPrefs prefs) {
    _localPrefs = prefs;
    return _patch(<String, Object?>{
      'notification_prefs': <String, bool>{
        'quotes': prefs.quotesOrderStatus,
        'order_status': prefs.quotesOrderStatus,
        'social': prefs.likesComments,
        'payouts': _payouts,
      },
    });
  }

  @override
  Future<Profile> setPrivacyPrefs(PrivacyPrefs prefs) async {
    _privacy = prefs;
    final profile = await me();
    if (profile == null) throw StateError('No signed-in profile');
    return profile;
  }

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
    final location = json['profile_location'] as Map<String, dynamic>?;
    final template = json['measurement_template'] as String?;
    if (prefs != null) {
      _payouts = prefs['payouts'] as bool? ?? _payouts;
      _localPrefs = _localPrefs.copyWith(
        quotesOrderStatus:
            (prefs['quotes'] as bool? ?? true) &&
            (prefs['order_status'] as bool? ?? true),
        likesComments: prefs['social'] as bool? ?? _localPrefs.likesComments,
      );
    }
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
      notificationPrefs: _localPrefs,
      privacyPrefs: _privacy,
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
      measurementTemplate: template == null
          ? null
          : MeasurementTemplate.values.asNameMap()[template],
    );
  }
}
