import 'package:apparule/src/core/data/api_errors.dart';
import 'package:apparule/src/features/auth/data/age_consent_repository.dart';
import 'package:apparule/src/features/auth/domain/parent_consent.dart';
import 'package:dio/dio.dart';

/// The age step over the engine: `PUT /api/v1/me/age-band` records the band
/// on the account (the date of birth is never sent), and `GET /api/v1/me`
/// says whether the signed-in account has answered. A 13 to 17 answer sends
/// the parent or guardian's name and address; the engine emails them a link
/// to approve the account, and `POST /api/v1/me/parent-consent` sends a new
/// one. An under-13 answer is refused by the engine (422 `under_13`) and
/// stores nothing.
class AgeConsentRepositoryApi implements AgeConsentRepository {
  AgeConsentRepositoryApi({required this._dio});

  final Dio _dio;

  @override
  Future<bool> isDone() => mapApiErrors(() async {
    final response = await _dio.get<Map<String, dynamic>>('/api/v1/me');
    return response.data?['age_band'] != null;
  });

  @override
  Future<bool> bodyOwed() => mapApiErrors(() async {
    final response = await _dio.get<Map<String, dynamic>>('/api/v1/me');
    final me = response.data;
    return me?['age_band'] == '18_plus' &&
        me?['body_chosen'] == false &&
        me?['body_step_done'] != true;
  });

  @override
  Future<void> confirmAdult() => _put(<String, Object?>{'band': '18_plus'});

  @override
  Future<void> declareUnder13() => _put(<String, Object?>{'band': 'under_13'});

  @override
  Future<void> requestParentConsent(
    String parentEmail, {
    required String parentName,
  }) => _put(<String, Object?>{
    'band': '13_17',
    'parent_consent': true,
    'parent_email': parentEmail,
    'parent_name': parentName,
  });

  @override
  Future<ParentConsentStatus?> parentConsent() => mapApiErrors(() async {
    final response = await _dio.get<Map<String, dynamic>>('/api/v1/me');
    return ParentConsentStatus.fromJson(response.data?['parent_consent']);
  });

  @override
  Future<ParentConsentStatus?> sendParentConsent(
    String parentEmail, {
    required String parentName,
  }) => mapApiErrors(() async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/api/v1/me/parent-consent',
      data: <String, Object?>{
        'parent_email': parentEmail,
        'parent_name': parentName,
      },
    );
    return ParentConsentStatus.fromJson(response.data?['parent_consent']);
  });

  Future<void> _put(Map<String, Object?> body) =>
      mapApiErrors(() => _dio.put<void>('/api/v1/me/age-band', data: body));
}
