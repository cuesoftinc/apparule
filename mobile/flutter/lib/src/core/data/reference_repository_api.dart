import 'package:apparule/src/core/data/api_errors.dart';
import 'package:apparule/src/core/data/api_json.dart';
import 'package:apparule/src/core/data/reference_repository.dart';
import 'package:dio/dio.dart';

/// `GET /api/v1/countries` and `GET /api/v1/fx-rates`.
class ReferenceRepositoryApi implements ReferenceRepository {
  const ReferenceRepositoryApi(this._dio);

  final Dio _dio;

  static const String countriesPath = '/api/v1/countries';
  static const String fxRatesPath = '/api/v1/fx-rates';

  @override
  Future<List<CountryInfo>> countries() => mapApiErrors(() async {
    final response = await _dio.get<Map<String, dynamic>>(countriesPath);
    return <CountryInfo>[
      for (final c in listOf(response.data?['items']))
        if (c['code'] is String && c['name'] is String)
          CountryInfo(
            code: (c['code'] as String).toUpperCase(),
            name: c['name'] as String,
            currency: (c['currency'] as String? ?? '').toUpperCase(),
          ),
    ];
  });

  @override
  Future<FxTable> fxRates() => mapApiErrors(() async {
    final response = await _dio.get<Map<String, dynamic>>(fxRatesPath);
    final json = response.data ?? <String, dynamic>{};
    return FxTable(
      base: (json['base'] as String? ?? '').toUpperCase(),
      perUnit: <String, double>{
        for (final r in listOf(json['rates']))
          if (r['currency'] is String && r['per_unit'] is num)
            (r['currency'] as String).toUpperCase(): (r['per_unit'] as num)
                .toDouble(),
      },
    );
  });
}
