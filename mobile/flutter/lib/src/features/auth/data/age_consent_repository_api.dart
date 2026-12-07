import 'package:apparule/src/core/data/api_errors.dart';
import 'package:apparule/src/features/auth/data/age_consent_repository.dart';
import 'package:dio/dio.dart';

/// The age step over the engine: `PUT /api/v1/me/age-band` records the band
/// on the account (the date of birth is never sent), and `GET /api/v1/me`
/// says whether the signed-in account has answered. A 13 to 17 answer sends
/// the parent's consent the person ticked; the engine keeps no parent
/// address and sends no email.
class AgeConsentRepositoryApi implements AgeConsentRepository {
  AgeConsentRepositoryApi({required this._dio});

  final Dio _dio;

  @override
  Future<bool> isDone() async {
    try {
      final response = await _dio.get<Map<String, dynamic>>('/api/v1/me');
      return response.data?['age_band'] != null;
    } on DioException {
      // Signed out, or offline: the router asks again once there is a session.
      return false;
    }
  }

  @override
  Future<void> confirmAdult() => _put(<String, Object?>{'band': '18_plus'});

  @override
  Future<void> requestParentConsent(String parentEmail) => _put(
    <String, Object?>{'band': '13_17', 'parent_consent': true},
  );

  Future<void> _put(Map<String, Object?> body) => mapApiErrors(
    () => _dio.put<void>('/api/v1/me/age-band', data: body),
  );
}
