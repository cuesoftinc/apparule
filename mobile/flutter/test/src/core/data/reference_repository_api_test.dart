import 'package:apparule/src/core/data/reference_repository_api.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../helpers/stub_dio.dart';

void main() {
  late Dio dio;

  setUp(() {
    dio = Dio(BaseOptions(baseUrl: 'https://api.example.com'))
      ..httpClientAdapter = StubAdapter((options, body) {
        return switch (options.path) {
          '/api/v1/countries' => stubJson(200, <String, Object?>{
            'items': <Object?>[
              <String, Object?>{
                'code': 'BR',
                'name': 'Brazil',
                'currency': 'BRL',
              },
              <String, Object?>{
                'code': 'aq',
                'name': 'Antarctica',
                'currency': '',
              },
              <String, Object?>{'name': 'No code'},
            ],
          }),
          '/api/v1/fx-rates' => stubJson(200, <String, Object?>{
            'base': 'NGN',
            'rates': <Object?>[
              <String, Object?>{'currency': 'NGN', 'per_unit': 1},
              <String, Object?>{'currency': 'gbp', 'per_unit': 1650.5},
            ],
          }),
          _ => stubJson(404, <String, Object?>{}),
        };
      });
  });

  test('countries are the served list', () async {
    final countries = await ReferenceRepositoryApi(dio).countries();

    expect(countries.map((c) => c.code), <String>['BR', 'AQ']);
    expect(countries.first.name, 'Brazil');
    expect(countries.first.currency, 'BRL');
    expect(countries.last.currency, '');
  });

  test('rates are the served table', () async {
    final rates = await ReferenceRepositoryApi(dio).fxRates();

    expect(rates.base, 'NGN');
    expect(rates.perUnit, <String, double>{'NGN': 1, 'GBP': 1650.5});
  });
}
