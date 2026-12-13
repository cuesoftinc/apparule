import 'package:dio/dio.dart';

/// The two endpoints an iPhone's App Attest proof needs besides the code
/// request itself.
abstract class ProofApi {
  /// `POST /api/v1/auth/proof/challenge`: a one-time challenge.
  Future<String> challenge();

  /// `POST /api/v1/auth/proof/attest`: registers [keyId] from Apple's
  /// [attestation], made under [challenge]. Completes once the API
  /// accepts it.
  Future<void> registerKey({
    required String keyId,
    required String challenge,
    required String attestation,
  });
}

/// [ProofApi] over the shared Dio client.
class ProofApiDio implements ProofApi {
  ProofApiDio(this._dio);

  static const String _challengePath = '/api/v1/auth/proof/challenge';
  static const String _attestPath = '/api/v1/auth/proof/attest';

  final Dio _dio;

  @override
  Future<String> challenge() async {
    final response = await _dio.post<Map<String, dynamic>>(_challengePath);
    final value = response.data?['challenge'];
    if (value is! String || value.isEmpty) {
      throw StateError('The proof challenge was empty');
    }
    return value;
  }

  @override
  Future<void> registerKey({
    required String keyId,
    required String challenge,
    required String attestation,
  }) async {
    await _dio.post<void>(
      _attestPath,
      data: {
        'key_id': keyId,
        'challenge': challenge,
        'attestation': attestation,
      },
      options: Options(contentType: Headers.jsonContentType),
    );
  }
}
