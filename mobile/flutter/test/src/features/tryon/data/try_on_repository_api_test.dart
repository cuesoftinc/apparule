import 'dart:convert';

import 'package:apparule/src/core/data/not_found.dart';
import 'package:apparule/src/features/body/domain/body_profile.dart';
import 'package:apparule/src/features/tryon/data/try_on_repository_api.dart';
import 'package:apparule/src/features/tryon/domain/try_on_look.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../../helpers/stub_dio.dart';

void main() {
  late StubAdapter adapter;
  late Dio dio;
  late Map<String, Object?> look;

  setUp(() {
    look = <String, Object?>{
      'post_id': 'p-1',
      'title': 'Mermaid Dress',
      'designer': <String, Object?>{
        'id': 'd-1',
        'username': 'ada.designs',
        'display_name': 'Ada Designs',
      },
      'city': 'Accra',
      'fabrics': <Object?>[
        <String, Object?>{'id': 'lace', 'name': 'Lace'},
        <String, Object?>{'id': 'silk', 'name': 'Silk'},
      ],
      'colours': <Object?>[
        <String, Object?>{'id': 'indigo', 'name': 'Indigo', 'tone': 'indigo'},
        <String, Object?>{'id': 'teal', 'name': 'Teal', 'tone': 'teal'},
      ],
      'fit_points': <Object?>[
        <String, Object?>{'region': 'waist', 'garment_max_cm': 72.5},
        <String, Object?>{'region': 'knee', 'garment_max_cm': 40},
      ],
      'size_label': 'Size 12',
      'size_note': 'Room at the hips.',
      'lead_days': 10,
      'price': <String, Object?>{'amount_minor': 250000, 'currency': 'GHS'},
      'render_url': null,
      'choice': <String, Object?>{
        'fabric_id': 'silk',
        'colour_id': null,
        'saved_at': '2026-12-07T10:00:00Z',
      },
    };
    dio = Dio(BaseOptions(baseUrl: 'https://api.example.com'));
    adapter = StubAdapter((options, body) {
      if (options.path == '/api/v1/posts/p-1/try-on') {
        return stubJson(200, look);
      }
      if (options.path == '/api/v1/posts/p-1/try-on/choice') {
        return stubJson(200, jsonDecode(body) as Object);
      }
      return stubJson(404, <String, Object?>{
        'error': <String, Object?>{'code': 'not_found', 'message': 'Not found'},
      });
    });
    dio.httpClientAdapter = adapter;
  });

  test('reads the served look, not a sample one', () async {
    final got = await TryOnRepositoryApi(dio).look('p-1');

    expect(got.id, 'p-1');
    expect(got.title, 'Mermaid Dress');
    expect(got.designer, 'Ada Designs');
    expect(got.city, 'Accra');
    expect(got.fabrics.map((f) => f.id), <String>['lace', 'silk']);
    expect(got.colours.map((c) => c.tone), <GarmentTone>[GarmentTone.indigo]);
    expect(got.fitPoints.single.region, BodyRegion.waist);
    expect(got.fitPoints.single.garmentMaxCm, 72.5);
    expect(got.sizeLabel, 'Size 12');
    expect(got.leadDays, 10);
    expect(got.priceCents, 250000);
    expect(got.currency, 'GHS');
    expect(got.renderUrl, isNull);
    expect(got.initialFabricId, 'silk');
    expect(got.initialColourId, 'indigo');
  });

  test('a post with no price, garment or render reads empty', () async {
    look = <String, Object?>{
      'post_id': 'p-1',
      'title': 'Wrap top',
      'designer': <String, Object?>{'username': 'ada.designs'},
      'city': '',
      'fabrics': <Object?>[],
      'colours': <Object?>[],
      'fit_points': <Object?>[],
      'size_label': '',
      'size_note': '',
      'lead_days': 0,
      'price': null,
      'render_url': null,
      'choice': null,
    };

    final got = await TryOnRepositoryApi(dio).look('p-1');

    expect(got.designer, 'ada.designs');
    expect(got.priceCents, isNull);
    expect(got.currency, isNull);
    expect(got.fabrics, isEmpty);
    expect(got.initialFabricId, isNull);
  });

  test('saving puts the choice on the server', () async {
    await TryOnRepositoryApi(dio).saveLook(postId: 'p-1', fabricId: 'lace');

    final put = adapter.requests.single;
    expect(put.options.method, 'PUT');
    expect(put.options.path, '/api/v1/posts/p-1/try-on/choice');
    expect(jsonDecode(put.body), <String, Object?>{
      'fabric_id': 'lace',
      'colour_id': null,
    });
  });

  test('a look the API does not serve is not found', () async {
    await expectLater(
      TryOnRepositoryApi(dio).look('gone'),
      throwsA(isA<NotFoundError>()),
    );
  });
}
