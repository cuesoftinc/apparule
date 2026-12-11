import 'package:apparule/src/core/data/api_errors.dart';
import 'package:apparule/src/core/data/api_json.dart';
import 'package:apparule/src/core/data/not_found.dart';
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

  @override
  Future<WholesaleOrder> placeOrder(
    String username, {
    required List<OrderDraftLine> lines,
    String note = '',
    String? inquiryId,
  }) => mapApiErrors(() async {
    try {
      return WholesaleOrder.fromJson(
        await _body(
          _dio.post<Object?>(
            '/api/v1/designers/${Uri.encodeComponent(username)}/wholesale-orders',
            data: <String, Object?>{
              'inquiry_id': ?inquiryId,
              'note': note,
              'lines': <Map<String, Object?>>[
                for (final line in lines) line.toJson(),
              ],
            },
          ),
        ),
      );
    } on DioException catch (error) {
      final body = error.response?.data;
      final err = body is Map ? body['error'] : null;
      final details = err is Map ? err['details'] : null;
      if (error.response?.statusCode == 422 &&
          details is Map<String, dynamic> &&
          details['reason'] == 'below_minimum') {
        throw BelowMinimumFailure.fromDetails(
          (err as Map)['message'] as String? ?? 'Below the minimum',
          details,
        );
      }
      rethrow;
    }
  });

  @override
  Future<List<WholesaleOrder>> orders({OrderState? state}) => mapApiErrors(
    () async => <WholesaleOrder>[
      for (final json in await fetchAll(
        _dio,
        '/api/v1/me/wholesale-orders',
        query: <String, Object?>{'state': ?state?.name},
      ))
        WholesaleOrder.fromJson(json),
    ],
  );

  @override
  Future<WholesaleOrder> order(String id) => mapApiErrors(() async {
    return WholesaleOrder.fromJson(
      await _body(_dio.get<Object?>('/api/v1/wholesale-orders/$id')),
    );
  });

  Future<WholesaleOrder> _orderAction(String id, String action, Object? data) =>
      mapApiErrors(() async {
        return WholesaleOrder.fromJson(
          await _body(
            _dio.post<Object?>(
              '/api/v1/wholesale-orders/$id/$action',
              data: data,
            ),
          ),
        );
      });

  @override
  Future<WholesaleOrder> acceptOrder(
    String id, {
    String note = '',
    int? leadTimeDays,
    Map<String, int> unitPrices = const <String, int>{},
  }) => _orderAction(id, 'accept', <String, Object?>{
    'note': note,
    'lead_time_days': ?leadTimeDays,
    if (unitPrices.isNotEmpty)
      'lines': <Map<String, Object?>>[
        for (final entry in unitPrices.entries)
          <String, Object?>{
            'line_id': entry.key,
            'unit_price_minor': entry.value,
          },
      ],
  });

  @override
  Future<WholesaleOrder> declineOrder(String id, {required String note}) =>
      _orderAction(id, 'decline', <String, Object?>{'note': note});

  @override
  Future<WholesaleOrder> cancelOrder(String id) =>
      _orderAction(id, 'cancel', null);

  @override
  Future<WholesaleOrder> fulfillOrder(String id) =>
      _orderAction(id, 'fulfill', null);

  @override
  Future<SampleRequest> requestSample(
    String username, {
    required String postId,
    required String sizeLabel,
    String note = '',
  }) => mapApiErrors(() async {
    return SampleRequest.fromJson(
      await _body(
        _dio.post<Object?>(
          '/api/v1/designers/${Uri.encodeComponent(username)}/sample-requests',
          data: <String, Object?>{
            'post_id': postId,
            'size_label': sizeLabel,
            'note': note,
          },
        ),
      ),
    );
  });

  @override
  Future<List<SampleRequest>> samples({SampleState? state}) => mapApiErrors(
    () async => <SampleRequest>[
      for (final json in await fetchAll(
        _dio,
        '/api/v1/me/sample-requests',
        query: <String, Object?>{'state': ?state?.name},
      ))
        SampleRequest.fromJson(json),
    ],
  );

  @override
  Future<SampleRequest> sample(String id) async {
    final found = (await samples()).where((s) => s.id == id);
    if (found.isEmpty) throw NotFoundError('No such sample request');
    return found.first;
  }

  Future<SampleRequest> _sampleAction(String id, String action, String note) =>
      mapApiErrors(() async {
        return SampleRequest.fromJson(
          await _body(
            _dio.post<Object?>(
              '/api/v1/sample-requests/$id/$action',
              data: <String, Object?>{'note': note},
            ),
          ),
        );
      });

  @override
  Future<SampleRequest> approveSample(String id, {String note = ''}) =>
      _sampleAction(id, 'approve', note);

  @override
  Future<SampleRequest> declineSample(String id, {required String note}) =>
      _sampleAction(id, 'decline', note);

  @override
  Future<SampleRequest> shipSample(String id, {String note = ''}) =>
      _sampleAction(id, 'ship', note);

  @override
  Future<String> lineSheetCsv(String username) => mapApiErrors(() async {
    final response = await _dio.get<String>(
      '/api/v1/designers/${Uri.encodeComponent(username)}/wholesale/line-sheet.csv',
      options: Options(responseType: ResponseType.plain),
    );
    return response.data ?? '';
  });
}
