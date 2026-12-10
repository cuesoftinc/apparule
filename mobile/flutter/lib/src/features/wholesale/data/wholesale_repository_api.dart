import 'package:apparule/src/core/data/api_errors.dart';
import 'package:apparule/src/core/data/api_json.dart';
import 'package:apparule/src/features/wholesale/data/wholesale_repository.dart';
import 'package:apparule/src/features/wholesale/domain/wholesale_models.dart';
import 'package:dio/dio.dart';

/// The real buyer and wholesale calls over `/api/v1`.
class WholesaleRepositoryApi implements WholesaleRepository {
  WholesaleRepositoryApi({required this._dio});

  final Dio _dio;

  Future<Map<String, dynamic>> _body(Future<Response<Object?>> call) async =>
      mapOf((await call).data);

  @override
  Future<BuyerProfile?> myProfile() async {
    try {
      return await mapApiErrors(
        () async => BuyerProfile.fromJson(
          await _body(_dio.get<Object?>('/api/v1/me/buyer-profile')),
        ),
      );
    } on Object catch (error) {
      if (error is NoAccessError && error.reason == 'buyer_required') {
        return null;
      }
      rethrow;
    }
  }

  @override
  Future<BuyerProfile> saveProfile(BuyerProfile profile) => mapApiErrors(
    () async {
      return BuyerProfile.fromJson(
        await _body(
          _dio.put<Object?>('/api/v1/me/buyer-profile', data: profile.toJson()),
        ),
      );
    },
  );

  @override
  Future<BuyerProfile> requestVerification({
    String evidenceUrl = '',
    String note = '',
  }) => mapApiErrors(() async {
    return BuyerProfile.fromJson(
      await _body(
        _dio.post<Object?>(
          '/api/v1/me/buyer-profile/verification',
          data: <String, Object?>{'evidence_url': evidenceUrl, 'note': note},
        ),
      ),
    );
  });

  @override
  Future<void> leave() => mapApiErrors(
    () async => _dio.delete<Object?>('/api/v1/me/buyer-profile'),
  );

  @override
  Future<WholesaleTerms> myTerms() => mapApiErrors(() async {
    final body = await _body(_dio.get<Object?>('/api/v1/me/wholesale'));
    return WholesaleTerms.fromJson(mapOf(body['terms']));
  });

  @override
  Future<List<WholesaleLook>> myLooks() => mapApiErrors(() async {
    final body = await _body(_dio.get<Object?>('/api/v1/me/wholesale'));
    return <WholesaleLook>[
      for (final json in body['looks'] as List<dynamic>? ?? const <Object?>[])
        if (json is Map<String, dynamic>) WholesaleLook.fromJson(json),
    ];
  });

  @override
  Future<void> saveLook(
    String postId, {
    required int priceMinor,
    required String currency,
    required int minUnits,
  }) => mapApiErrors(
    () async => _dio.put<Object?>(
      '/api/v1/me/wholesale/looks/$postId',
      data: <String, Object?>{
        'price_minor': priceMinor,
        'currency': currency,
        'min_units': minUnits,
        'visible': true,
      },
    ),
  );

  @override
  Future<void> removeLook(String postId) => mapApiErrors(
    () async => _dio.delete<Object?>('/api/v1/me/wholesale/looks/$postId'),
  );

  @override
  Future<WholesaleTerms> saveTerms(WholesaleTerms terms) =>
      mapApiErrors(() async {
        return WholesaleTerms.fromJson(
          await _body(
            _dio.put<Object?>('/api/v1/me/wholesale', data: terms.toJson()),
          ),
        );
      });

  @override
  Future<WholesaleCollection> collection(String username) =>
      mapApiErrors(() async {
        return WholesaleCollection.fromJson(
          await _body(
            _dio.get<Object?>(
              '/api/v1/designers/${Uri.encodeComponent(username)}/wholesale',
            ),
          ),
        );
      });

  @override
  Future<Inquiry> startInquiry(
    String username, {
    required String subject,
    required String message,
  }) => mapApiErrors(() async {
    return Inquiry.fromJson(
      await _body(
        _dio.post<Object?>(
          '/api/v1/designers/${Uri.encodeComponent(username)}/wholesale-inquiries',
          data: <String, Object?>{'subject': subject, 'message': message},
        ),
      ),
    );
  });

  @override
  Future<List<Inquiry>> inquiries() => mapApiErrors(
    () async => <Inquiry>[
      for (final json in await fetchAll(_dio, '/api/v1/me/wholesale-inquiries'))
        Inquiry.fromJson(json),
    ],
  );

  @override
  Future<Inquiry> inquiry(String id) => mapApiErrors(() async {
    return Inquiry.fromJson(
      await _body(_dio.get<Object?>('/api/v1/wholesale-inquiries/$id')),
    );
  });

  @override
  Future<Inquiry> reply(String id, String body, {WholesaleQuote? quote}) =>
      mapApiErrors(() async {
        await _dio.post<Object?>(
          '/api/v1/wholesale-inquiries/$id/messages',
          data: <String, Object?>{'body': body, 'quote': quote?.toJson()},
        );
        return Inquiry.fromJson(
          await _body(_dio.get<Object?>('/api/v1/wholesale-inquiries/$id')),
        );
      });

  @override
  Future<Inquiry> close(String id) => mapApiErrors(() async {
    return Inquiry.fromJson(
      await _body(_dio.post<Object?>('/api/v1/wholesale-inquiries/$id/close')),
    );
  });
}
