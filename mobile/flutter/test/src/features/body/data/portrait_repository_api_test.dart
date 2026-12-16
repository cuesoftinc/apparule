import 'dart:convert';

import 'package:apparule/src/core/data/api_errors.dart';
import 'package:apparule/src/core/data/not_found.dart';
import 'package:apparule/src/features/body/data/portrait_repository.dart';
import 'package:apparule/src/features/tryon/data/try_on_repository.dart';
import 'package:apparule/src/features/tryon/domain/try_on_render.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../../helpers/stub_dio.dart';

void main() {
  late StubAdapter adapter;
  late Dio dio;
  late ResponseBody Function() postAnswer;
  late ResponseBody Function() getAnswer;
  late ResponseBody Function() deleteAnswer;

  ResponseBody failure(int status, String code) =>
      stubJson(status, <String, Object?>{
        'error': <String, Object?>{'code': code, 'message': code},
      });

  setUp(() {
    postAnswer = () => stubJson(200, <String, Object?>{
      'status': 'ready',
      'image_url': 'https://cdn.example/p.jpg?sig=1',
      'person_kind': 'photo',
    });
    getAnswer = () => ResponseBody.fromString(
      'null',
      200,
      headers: <String, List<String>>{
        Headers.contentTypeHeader: <String>[Headers.jsonContentType],
      },
    );
    deleteAnswer = () => ResponseBody.fromString('', 204);
    dio = Dio(BaseOptions(baseUrl: 'https://api.example.com'));
    adapter = StubAdapter((options, body) {
      if (options.path == '/api/v1/me/measure/portrait') {
        return switch (options.method) {
          'POST' => postAnswer(),
          'DELETE' => deleteAnswer(),
          _ => getAnswer(),
        };
      }
      if (options.path == '/api/v1/me/try-on-consent') {
        return options.method == 'PUT'
            ? stubJson(200, jsonDecode(body) as Object)
            : stubJson(200, <String, Object?>{'try_on_photo_consent': true});
      }
      return failure(404, 'not_found');
    });
    dio.httpClientAdapter = adapter;
  });

  test('a 200 is the portrait, with who it shows', () async {
    final got = await PortraitRepositoryApi(dio).render();

    final post = adapter.requests.single;
    expect(post.options.method, 'POST');
    expect(post.options.path, '/api/v1/me/measure/portrait');
    // This app asks which body to show, so the API may answer that it must.
    expect(post.options.headers['X-Apparule-Handles'], 'body_choice_required');
    expect(got.ready, isTrue);
    expect(got.imageUrl, 'https://cdn.example/p.jpg?sig=1');
    expect(got.personKind, TryOnPersonKind.photo);
  });

  test('a 202 is still rendering', () async {
    postAnswer = () => stubJson(202, <String, Object?>{'status': 'rendering'});
    final got = await PortraitRepositoryApi(dio).render();
    expect(got.ready, isFalse);
  });

  test('a 200 with no picture is a failure', () async {
    postAnswer = () => stubJson(200, <String, Object?>{'status': 'ready'});
    await expectLater(PortraitRepositoryApi(dio).render(), throwsStateError);
  });

  test('failure reads the held portrait with a GET and never asks', () async {
    expect(await PortraitRepositoryApi(dio).failure(), isNull);
    getAnswer = () => stubJson(200, <String, Object?>{
      'status': 'failed',
      'reason': 'The picture could not be finished; try again.',
    });
    final failed = await PortraitRepositoryApi(dio).failure();
    expect(failed?.failed, isTrue);
    expect(failed?.providerUnavailable, isFalse);
    getAnswer = () => stubJson(200, <String, Object?>{
      'status': 'failed',
      'reason': 'render_provider_out_of_credits',
    });
    expect(
      (await PortraitRepositoryApi(dio).failure())?.providerUnavailable,
      isTrue,
    );
    getAnswer = () => stubJson(200, <String, Object?>{'status': 'rendering'});
    expect(await PortraitRepositoryApi(dio).failure(), isNull);
    expect(
      adapter.requests.map((r) => r.options.method),
      everyElement('GET'),
    );
  });

  test('409 body_choice_required asks which body to show', () async {
    postAnswer = () => failure(409, 'body_choice_required');
    await expectLater(
      PortraitRepositoryApi(dio).render(),
      throwsA(isA<BodyChoiceRequiredError>()),
    );
  });

  test('409 no_person keeps the 3D body alone', () async {
    postAnswer = () => failure(409, 'no_person');
    await expectLater(
      PortraitRepositoryApi(dio).render(),
      throwsA(isA<NoPersonError>()),
    );
  });

  test('409 consent_required asks for consent', () async {
    postAnswer = () => failure(409, 'consent_required');
    await expectLater(
      PortraitRepositoryApi(dio).render(),
      throwsA(isA<ConsentRequiredError>()),
    );
  });

  test('another 409 stays the API failure', () async {
    postAnswer = () => failure(409, 'busy');
    await expectLater(
      PortraitRepositoryApi(dio).render(),
      throwsA(isA<ApiFailure>()),
    );
  });

  test('503 capability_unavailable is the portrait being off', () async {
    postAnswer = () => failure(503, 'capability_unavailable');
    await expectLater(
      PortraitRepositoryApi(dio).render(),
      throwsA(isA<RenderUnavailableError>()),
    );
  });

  test('a 429 carries Retry-After', () async {
    postAnswer = () => ResponseBody.fromString(
      jsonEncode(<String, Object?>{
        'error': <String, Object?>{'code': 'rate_limited', 'message': 'Slow'},
      }),
      429,
      headers: <String, List<String>>{
        Headers.contentTypeHeader: <String>[Headers.jsonContentType],
        'retry-after': <String>['90'],
      },
    );
    await expectLater(
      PortraitRepositoryApi(dio).render(),
      throwsA(
        isA<RateLimitedError>().having(
          (e) => e.retryAfter,
          'retryAfter',
          const Duration(seconds: 90),
        ),
      ),
    );
  });

  group('the latest portrait', () {
    test('null is none', () async {
      expect(await PortraitRepositoryApi(dio).latest(), isNull);
    });

    test('a ready one is read', () async {
      getAnswer = () => stubJson(200, <String, Object?>{
        'status': 'ready',
        'image_url': 'https://cdn.example/old.jpg',
      });
      final got = await PortraitRepositoryApi(dio).latest();
      expect(got!.imageUrl, 'https://cdn.example/old.jpg');
      expect(adapter.requests.single.options.method, 'GET');
    });

    test('one still being made is not a picture to show', () async {
      getAnswer = () => stubJson(200, <String, Object?>{'status': 'rendering'});
      expect(await PortraitRepositoryApi(dio).latest(), isNull);
    });

    test('a failed one is read as failed, to show Try Again', () async {
      getAnswer = () => stubJson(200, <String, Object?>{'status': 'failed'});
      expect((await PortraitRepositoryApi(dio).latest())!.failed, isTrue);
    });

    test('a 404 is not found', () async {
      getAnswer = () => failure(404, 'not_found');
      await expectLater(
        PortraitRepositoryApi(dio).latest(),
        throwsA(isA<NotFoundError>()),
      );
    });
  });

  test('deleting removes the portraits', () async {
    await PortraitRepositoryApi(dio).deletePortrait();
    final delete = adapter.requests.single;
    expect(delete.options.method, 'DELETE');
    expect(delete.options.path, '/api/v1/me/measure/portrait');
  });

  test('a delete the server refuses throws', () async {
    deleteAnswer = () => failure(404, 'not_found');
    await expectLater(
      PortraitRepositoryApi(dio).deletePortrait(),
      throwsA(isA<NotFoundError>()),
    );
  });

  test('the consent is the one answer Try On reads', () async {
    expect(
      await PortraitRepositoryApi(dio).photoConsent(),
      PhotoConsent.allowed,
    );
    await PortraitRepositoryApi(dio).setPhotoConsent(allowed: false);
    final put = adapter.requests.last;
    expect(put.options.path, '/api/v1/me/try-on-consent');
    expect(jsonDecode(put.body), <String, Object?>{
      'try_on_photo_consent': false,
    });
  });
}
