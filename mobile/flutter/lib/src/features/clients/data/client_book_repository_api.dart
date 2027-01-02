import 'package:apparule/src/core/data/api_errors.dart';
import 'package:apparule/src/core/data/api_json.dart';
import 'package:apparule/src/core/paging/paged_state.dart';
import 'package:apparule/src/features/clients/data/client_book_repository.dart';
import 'package:apparule/src/features/clients/domain/client_book.dart';
import 'package:apparule/src/features/measurements/data/capture_draft_store.dart';
import 'package:apparule/src/features/measurements/domain/measurement_session.dart';
import 'package:apparule/src/features/measurements/domain/measurement_template.dart';
import 'package:dio/dio.dart';

/// The client book over the API: `/designer/clients` (the designer's book,
/// visible to its designer only) and `/me/measurement-shares` (a client's own
/// consent, revocable).
class ClientBookRepositoryApi implements ClientBookRepository {
  const ClientBookRepositoryApi(this._dio);

  final Dio _dio;

  static const String _clients = '/api/v1/designer/clients';
  static const String _shares = '/api/v1/me/measurement-shares';

  static String _client(String id) => '$_clients/${Uri.encodeComponent(id)}';

  @override
  Future<PagedPage<Client>> clientsPage({
    String query = '',
    ClientSort sort = ClientSort.name,
    String? cursor,
  }) => mapApiErrors(() async {
    final page = await fetchPage(
      _dio,
      _clients,
      query: <String, Object?>{
        if (query.trim().isNotEmpty) 'q': query.trim(),
        'sort': ?sort.wire,
      },
      cursor: cursor,
      limit: 20,
    );
    return PagedPage<Client>(<Client>[
      for (final json in page.items) clientFromJson(json),
    ], page.nextCursor);
  });

  @override
  Future<ClientDetail> client(String id) => mapApiErrors(() async {
    final response = await _dio.get<Map<String, dynamic>>(_client(id));
    return clientDetailFromJson(response.data ?? <String, dynamic>{});
  });

  static Map<String, Object?> _body(ClientInput input) => <String, Object?>{
    'name': input.name,
    'contact': input.contact,
    'notes': input.notes,
    'template': input.template?.name,
  };

  @override
  Future<ClientDetail> create(ClientInput input) => mapApiErrors(() async {
    final response = await _dio.post<Map<String, dynamic>>(
      _clients,
      data: _body(input),
    );
    return clientDetailFromJson(response.data ?? <String, dynamic>{});
  });

  @override
  Future<ClientDetail> update(String id, ClientInput input) =>
      mapApiErrors(() async {
        final response = await _dio.patch<Map<String, dynamic>>(
          _client(id),
          data: _body(input),
        );
        return clientDetailFromJson(response.data ?? <String, dynamic>{});
      });

  @override
  Future<void> remove(String id) => mapApiErrors(() async {
    await _dio.delete<void>(_client(id));
  });

  @override
  Future<void> addManualSession(
    String id,
    Map<String, double> valuesCm, {
    double? heightCm,
    double? weightKg,
  }) => mapApiErrors(() async {
    await _dio.post<Map<String, dynamic>>(
      '${_client(id)}/sessions',
      data: <String, Object?>{
        'method': 'manual',
        'measurements': <Map<String, Object?>>[
          for (final e in valuesCm.entries)
            <String, Object?>{'name': e.key, 'value_cm': e.value},
        ],
        'input_height_cm': ?heightCm,
        'input_weight_kg': ?weightKg,
      },
      options: Options(
        headers: <String, Object?>{'Idempotency-Key': newIdempotencyKey()},
      ),
    );
  });

  @override
  Future<ClientDetail> requestShare(String id, String username) =>
      mapApiErrors(() async {
        final response = await _dio.post<Map<String, dynamic>>(
          '${_client(id)}/share',
          data: <String, Object?>{'username': username},
        );
        return clientDetailFromJson(response.data ?? <String, dynamic>{});
      });

  @override
  Future<ClientDetail> stopShare(String id) => mapApiErrors(() async {
    final response = await _dio.delete<Map<String, dynamic>>(
      '${_client(id)}/share',
    );
    return clientDetailFromJson(response.data ?? <String, dynamic>{});
  });

  @override
  Future<void> sendCopy(String id) => mapApiErrors(() async {
    await _dio.post<Map<String, dynamic>>(
      '${_client(id)}/copy',
      data: <String, Object?>{'consent_confirmed': true},
    );
  });

  @override
  Future<void> askConsent(String id, List<String> measures) =>
      mapApiErrors(() async {
        await _dio.post<Map<String, dynamic>>(
          '${_client(id)}/consent',
          data: <String, Object?>{'measures': measures},
        );
      });

  @override
  Future<void> cancelConsent(String id) => mapApiErrors(() async {
    await _dio.delete<void>('${_client(id)}/consent');
  });

  @override
  Future<void> revokeCopies(String id) => mapApiErrors(() async {
    await _dio.delete<void>('${_client(id)}/copy');
  });

  @override
  Future<PagedPage<MeasurementShare>> mySharesPage({String? cursor}) =>
      mapApiErrors(() async {
        final page = await fetchPage(
          _dio,
          _shares,
          cursor: cursor,
          limit: 20,
        );
        return PagedPage<MeasurementShare>(<MeasurementShare>[
          for (final json in page.items) measurementShareFromJson(json),
        ], page.nextCursor);
      });

  @override
  Future<MeasurementShare> shareWith(String designerUsername) =>
      mapApiErrors(() async {
        final response = await _dio.post<Map<String, dynamic>>(
          _shares,
          data: <String, Object?>{'designer': designerUsername},
        );
        return measurementShareFromJson(response.data ?? <String, dynamic>{});
      });

  @override
  Future<MeasurementShare> acceptShare(String id) => mapApiErrors(() async {
    final response = await _dio.post<Map<String, dynamic>>(
      '$_shares/${Uri.encodeComponent(id)}/accept',
    );
    return measurementShareFromJson(response.data ?? <String, dynamic>{});
  });

  @override
  Future<void> revokeShare(String id) => mapApiErrors(() async {
    await _dio.delete<void>('$_shares/${Uri.encodeComponent(id)}');
  });
}

DateTime? _date(Object? value) =>
    value is String ? DateTime.tryParse(value) : null;

ClientShare? _share(Object? value) {
  if (value is! Map<String, dynamic>) return null;
  return ClientShare(
    id: value['id'] as String,
    status: ShareStatus.fromWire(value['status'] as String?),
    requestedByDesigner: value['requested_by'] == 'designer',
    username: value['username'] as String? ?? '',
    displayName: value['display_name'] as String? ?? '',
  );
}

ClientConsent? _consent(Object? value) {
  if (value is! Map<String, dynamic>) return null;
  final state = ConsentState.fromWire(value['state'] as String?);
  if (state == null) return null;
  return ClientConsent(
    state: state,
    channel: value['channel'] as String? ?? '',
    measures: <String>[
      for (final name in value['measures'] as List<dynamic>? ?? <dynamic>[])
        name.toString(),
    ],
    answeredByParent: value['answered_by'] == 'parent',
    requestedAt: _date(value['requested_at']),
    expiresAt: _date(value['expires_at']),
    decidedAt: _date(value['decided_at']),
    withdrawnAt: _date(value['withdrawn_at']),
    askAgainAfter: _date(value['ask_again_after']),
  );
}

MeasurementTemplate? _template(Object? value) => switch (value) {
  'women' => MeasurementTemplate.women,
  'men' => MeasurementTemplate.men,
  _ => null,
};

/// A book entry as `GET /designer/clients` writes it.
Client clientFromJson(Map<String, dynamic> json) => Client(
  id: json['id'] as String,
  name: json['name'] as String? ?? '',
  contact: json['contact'] as String? ?? '',
  notes: json['notes'] as String? ?? '',
  template: _template(json['template']),
  shared: json['origin'] == 'shared',
  share: _share(json['share']),
  consent: _consent(json['consent']),
  measuredAt: _date(json['measured_at']),
  sessionCount: (json['session_count'] as num?)?.toInt() ?? 0,
  orderCount: (json['order_count'] as num?)?.toInt() ?? 0,
  createdAt: _date(json['created_at']) ?? DateTime.now(),
);

Measurement _measurement(Map<String, dynamic> row, String method) =>
    Measurement(
      id: row['id'] as String? ?? row['name'] as String,
      name: row['name'] as String,
      valueCm: (row['value_cm'] as num).toDouble(),
      confidence: (row['confidence'] as num?)?.toDouble(),
      source: measurementSource(method, row['source']),
      lessCertain: row['less_certain'] == true,
      toFloor: row['to_floor'] == true,
    );

/// A client with their measurements as `GET /designer/clients/{id}` writes it.
ClientDetail clientDetailFromJson(Map<String, dynamic> json) {
  final sessions = <ClientSession>[
    for (final s in listOf(json['sessions']))
      ClientSession(
        id: s['id'] as String,
        fromClient: s['source'] == 'shared',
        method: s['method'] as String? ?? 'manual',
        status: SessionStatus.fromWireName(s['status'] as String? ?? ''),
        inputHeightCm: (s['input_height_cm'] as num?)?.toDouble(),
        inputWeightKg: (s['input_weight_kg'] as num?)?.toDouble(),
        measurements: <Measurement>[
          for (final m in listOf(s['measurements']))
            _measurement(m, s['method'] as String? ?? 'manual'),
        ],
        createdAt: _date(s['created_at']) ?? DateTime.now(),
      ),
  ];
  // The newest values come from several sessions: each by its own method.
  final methods = <String, String>{for (final s in sessions) s.id: s.method};
  return ClientDetail(
    client: clientFromJson(json),
    latest: <Measurement>[
      for (final m in listOf(json['latest']))
        _measurement(m, methods[m['session_id']] ?? ''),
    ],
    sessions: sessions,
    orders: <ClientOrder>[
      for (final o in listOf(json['orders']))
        ClientOrder(
          id: o['id'] as String,
          orderNumber: o['order_number'] as String? ?? '',
          caption: o['caption'] as String? ?? '',
          status: o['status'] as String? ?? '',
        ),
    ],
  );
}

MeasurementShare measurementShareFromJson(Map<String, dynamic> json) =>
    MeasurementShare(
      id: json['id'] as String,
      status: ShareStatus.fromWire(json['status'] as String?),
      requestedByDesigner: json['requested_by'] == 'designer',
      username: json['username'] as String? ?? '',
      displayName: json['display_name'] as String? ?? '',
    );
