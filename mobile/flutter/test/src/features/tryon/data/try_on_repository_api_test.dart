import 'dart:convert';

import 'package:apparule/src/core/data/api_errors.dart';
import 'package:apparule/src/core/data/not_found.dart';
import 'package:apparule/src/features/body/domain/body_profile.dart';
import 'package:apparule/src/features/tryon/data/try_on_repository.dart';
import 'package:apparule/src/features/tryon/data/try_on_repository_api.dart';
import 'package:apparule/src/features/tryon/domain/garment_3d.dart';
import 'package:apparule/src/features/tryon/domain/try_on_look.dart';
import 'package:apparule/src/features/tryon/domain/try_on_render.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../../helpers/stub_dio.dart';

void main() {
  late StubAdapter adapter;
  late Dio dio;
  late Map<String, Object?> look;
  late ResponseBody Function() fitAnswer;
  late ResponseBody Function(String body) renderAnswer;
  late ResponseBody Function() consentAnswer;
  late ResponseBody Function() deleteAnswer;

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
    fitAnswer = () => stubJson(200, <String, Object?>{
      'status': 'ready',
      'glb_url': 'https://cdn.example/fit.glb',
      'body_included': true,
    });
    renderAnswer = (_) => stubJson(200, <String, Object?>{
      'status': 'ready',
      'image_url': 'https://cdn.example/r.jpg?sig=1',
      'person_kind': 'photo',
    });
    consentAnswer = () =>
        stubJson(200, <String, Object?>{'try_on_photo_consent': true});
    deleteAnswer = () => ResponseBody.fromString('', 204);
    dio = Dio(BaseOptions(baseUrl: 'https://api.example.com'));
    adapter = StubAdapter((options, body) {
      if (options.path == '/api/v1/posts/p-1/try-on') {
        return stubJson(200, look);
      }
      if (options.path == '/api/v1/posts/p-1/try-on/choice') {
        return stubJson(200, jsonDecode(body) as Object);
      }
      if (options.path == '/api/v1/posts/p-1/try-on/fit') {
        return fitAnswer();
      }
      if (options.path == '/api/v1/posts/p-1/try-on/render') {
        return options.method == 'DELETE' ? deleteAnswer() : renderAnswer(body);
      }
      if (options.path == '/api/v1/me/try-on-consent') {
        return options.method == 'PUT'
            ? stubJson(200, jsonDecode(body) as Object)
            : consentAnswer();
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
    expect(got.savedFabricId, 'silk');
    expect(got.savedColourId, isNull);
    expect(got.garment3d, isNull);
    expect(got.isTryable, isFalse);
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
    expect(got.garment3d, isNull);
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

  test('reads the 3D garment the post carries', () async {
    look['garment_3d'] = <String, Object?>{
      'status': 'ready',
      'kind': 'sketch',
      'glb_url': 'https://cdn.example/g.glb',
      'preview_url': 'https://cdn.example/g.png',
      'wearer': 'female',
      'base_colour': '#8e9ab5',
    };

    final got = await TryOnRepositoryApi(dio).look('p-1');

    expect(got.isTryable, isTrue);
    expect(got.garment3d!.kind, Garment3dKind.sketch);
    expect(got.garment3d!.glbUrl, 'https://cdn.example/g.glb');
    expect(got.garment3d!.wearer, 'female');
    expect(got.garment3d!.baseColour, '#8e9ab5');
  });

  test('a garment still being made is not tryable', () async {
    look['garment_3d'] = <String, Object?>{
      'status': 'processing',
      'kind': 'post',
      'glb_url': null,
    };

    final got = await TryOnRepositoryApi(dio).look('p-1');

    expect(got.garment3d!.status, Garment3dStatus.processing);
    expect(got.isTryable, isFalse);
  });

  group('fit', () {
    test('a 200 is the fitted glb', () async {
      final fit = await TryOnRepositoryApi(dio).fit('p-1');

      expect(adapter.requests.single.options.method, 'POST');
      expect(fit.processing, isFalse);
      expect(fit.glbUrl, 'https://cdn.example/fit.glb');
    });

    test('a 202 is still processing', () async {
      fitAnswer = () =>
          stubJson(202, <String, Object?>{'status': 'processing'});

      final fit = await TryOnRepositoryApi(dio).fit('p-1');

      expect(fit.processing, isTrue);
      expect(fit.glbUrl, isNull);
    });

    test('a 200 ready without a glb is an error, not more waiting', () async {
      fitAnswer = () => stubJson(200, <String, Object?>{'status': 'ready'});

      await expectLater(
        TryOnRepositoryApi(dio).fit('p-1'),
        throwsA(isA<StateError>()),
      );
    });

    test('a 409 no_measurements hands off to Measure', () async {
      fitAnswer = () => stubJson(409, <String, Object?>{
        'error': <String, Object?>{
          'code': 'no_measurements',
          'message': 'No measurements',
        },
      });

      await expectLater(
        TryOnRepositoryApi(dio).fit('p-1'),
        throwsA(isA<NoMeasurementsError>()),
      );
    });

    test('another 409 stays the API failure', () async {
      fitAnswer = () => stubJson(409, <String, Object?>{
        'error': <String, Object?>{'code': 'busy', 'message': 'Busy'},
      });

      await expectLater(
        TryOnRepositoryApi(dio).fit('p-1'),
        throwsA(isA<ApiFailure>()),
      );
    });

    test('a 404 is not found', () async {
      fitAnswer = () => stubJson(404, <String, Object?>{
        'error': <String, Object?>{'code': 'not_found', 'message': 'None'},
      });

      await expectLater(
        TryOnRepositoryApi(dio).fit('p-1'),
        throwsA(isA<NotFoundError>()),
      );
    });
  });

  group('render', () {
    ResponseBody failure(int status, String code) =>
        stubJson(status, <String, Object?>{
          'error': <String, Object?>{'code': code, 'message': code},
        });

    test('a 200 is the picture, with who it shows', () async {
      final got = await TryOnRepositoryApi(
        dio,
      ).render('p-1', fabricId: 'lace', colourId: 'indigo');

      final post = adapter.requests.single;
      expect(post.options.method, 'POST');
      expect(post.options.path, '/api/v1/posts/p-1/try-on/render');
      expect(jsonDecode(post.body), <String, Object?>{
        'fabric_id': 'lace',
        'colour_id': 'indigo',
      });
      expect(got.ready, isTrue);
      expect(got.imageUrl, 'https://cdn.example/r.jpg?sig=1');
      expect(got.personKind, TryOnPersonKind.photo);
    });

    test(
      'no choice sends an empty body, a body render reads as body',
      () async {
        renderAnswer = (_) => stubJson(200, <String, Object?>{
          'status': 'ready',
          'image_url': 'https://cdn.example/b.jpg',
          'person_kind': 'body',
        });

        final got = await TryOnRepositoryApi(dio).render('p-1');

        expect(jsonDecode(adapter.requests.single.body), <String, Object?>{});
        expect(got.personKind, TryOnPersonKind.body);
      },
    );

    test('a 202 is still rendering', () async {
      renderAnswer = (_) =>
          stubJson(202, <String, Object?>{'status': 'rendering'});

      final got = await TryOnRepositoryApi(dio).render('p-1');

      expect(got.ready, isFalse);
      expect(got.imageUrl, isNull);
    });

    test('a 200 with no picture is a failure, not a blank one', () async {
      renderAnswer = (_) => stubJson(200, <String, Object?>{'status': 'ready'});

      await expectLater(
        TryOnRepositoryApi(dio).render('p-1'),
        throwsStateError,
      );
    });

    test('409 no_person hands off to Measure', () async {
      renderAnswer = (_) => failure(409, 'no_person');
      await expectLater(
        TryOnRepositoryApi(dio).render('p-1'),
        throwsA(isA<NoPersonError>()),
      );
    });

    test('409 consent_required asks for consent', () async {
      renderAnswer = (_) => failure(409, 'consent_required');
      await expectLater(
        TryOnRepositoryApi(dio).render('p-1'),
        throwsA(isA<ConsentRequiredError>()),
      );
    });

    test('another 409 stays the API failure', () async {
      renderAnswer = (_) => failure(409, 'busy');
      await expectLater(
        TryOnRepositoryApi(dio).render('p-1'),
        throwsA(isA<ApiFailure>()),
      );
    });

    test('503 capability_unavailable is the picture being off', () async {
      renderAnswer = (_) => failure(503, 'capability_unavailable');
      await expectLater(
        TryOnRepositoryApi(dio).render('p-1'),
        throwsA(isA<RenderUnavailableError>()),
      );
    });

    test('a 429 carries Retry-After', () async {
      renderAnswer = (_) => ResponseBody.fromString(
        jsonEncode(<String, Object?>{
          'error': <String, Object?>{'code': 'rate_limited', 'message': 'Slow'},
        }),
        429,
        headers: <String, List<String>>{
          Headers.contentTypeHeader: <String>[Headers.jsonContentType],
          'retry-after': <String>['120'],
        },
      );

      await expectLater(
        TryOnRepositoryApi(dio).render('p-1'),
        throwsA(
          isA<RateLimitedError>().having(
            (e) => e.retryAfter,
            'retryAfter',
            const Duration(seconds: 120),
          ),
        ),
      );
    });

    test('a 404 is not found', () async {
      renderAnswer = (_) => failure(404, 'not_found');
      await expectLater(
        TryOnRepositoryApi(dio).render('p-1'),
        throwsA(isA<NotFoundError>()),
      );
    });
  });

  group('the look carries the previous picture', () {
    test('a ready render is read', () async {
      look['render'] = <String, Object?>{
        'status': 'ready',
        'image_url': 'https://cdn.example/old.jpg',
        'person_kind': 'body',
      };

      final got = await TryOnRepositoryApi(dio).look('p-1');

      expect(got.render!.ready, isTrue);
      expect(got.render!.imageUrl, 'https://cdn.example/old.jpg');
      expect(got.render!.personKind, TryOnPersonKind.body);
    });

    test('a render still being made is not a picture', () async {
      look['render'] = <String, Object?>{'status': 'rendering'};
      final got = await TryOnRepositoryApi(dio).look('p-1');
      expect(got.render!.ready, isFalse);
    });

    test('null, or a ready one with no URL, is no picture', () async {
      look['render'] = null;
      expect((await TryOnRepositoryApi(dio).look('p-1')).render, isNull);
      look['render'] = <String, Object?>{'status': 'ready'};
      expect((await TryOnRepositoryApi(dio).look('p-1')).render, isNull);
    });
  });

  group('consent and delete', () {
    test("reads the shopper's answer", () async {
      expect(
        await TryOnRepositoryApi(dio).photoConsent(),
        PhotoConsent.allowed,
      );
      consentAnswer = () => stubJson(200, <String, Object?>{
        'try_on_photo_consent': false,
        'updated_at': null,
      });
      expect(
        await TryOnRepositoryApi(dio).photoConsent(),
        PhotoConsent.unasked,
      );
      expect(adapter.requests.first.options.path, '/api/v1/me/try-on-consent');
    });

    test('a no with the time it was said is a Not Now, kept', () async {
      // The server's column is a plain bool defaulting to false: only the
      // time of the last answer tells a decline from a question never asked.
      consentAnswer = () => stubJson(200, <String, Object?>{
        'try_on_photo_consent': false,
        'updated_at': '2026-12-13T21:02:00Z',
      });
      expect(
        await TryOnRepositoryApi(dio).photoConsent(),
        PhotoConsent.declined,
      );
    });

    test('puts the answer', () async {
      await TryOnRepositoryApi(dio).setPhotoConsent(allowed: true);

      final put = adapter.requests.single;
      expect(put.options.method, 'PUT');
      expect(put.options.path, '/api/v1/me/try-on-consent');
      expect(jsonDecode(put.body), <String, Object?>{
        'try_on_photo_consent': true,
      });
    });

    test("deleting removes the look's pictures", () async {
      await TryOnRepositoryApi(dio).deleteRender('p-1');

      final delete = adapter.requests.single;
      expect(delete.options.method, 'DELETE');
      expect(delete.options.path, '/api/v1/posts/p-1/try-on/render');
    });

    test('a delete the server refuses throws', () async {
      deleteAnswer = () => stubJson(404, <String, Object?>{
        'error': <String, Object?>{'code': 'not_found', 'message': 'None'},
      });
      await expectLater(
        TryOnRepositoryApi(dio).deleteRender('p-1'),
        throwsA(isA<NotFoundError>()),
      );
    });
  });
}
