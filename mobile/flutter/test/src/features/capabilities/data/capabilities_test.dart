import 'dart:convert';
import 'dart:typed_data';

import 'package:apparule/src/features/capabilities/data/capabilities.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

class _Adapter implements HttpClientAdapter {
  _Adapter(this._reply);

  final ResponseBody Function(RequestOptions options) _reply;
  final List<String> paths = <String>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    paths.add(options.path);
    return _reply(options);
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody _json(Object body, [int status = 200]) => ResponseBody.fromString(
  jsonEncode(body),
  status,
  headers: <String, List<String>>{
    Headers.contentTypeHeader: <String>[Headers.jsonContentType],
  },
);

DioException _refusal(String code, {String? capability}) {
  final options = RequestOptions(path: '/api/v1/media/tickets');
  return DioException(
    requestOptions: options,
    response: Response<Object>(
      requestOptions: options,
      statusCode: 503,
      data: <String, Object>{
        'error': <String, Object>{
          'code': code,
          'message': 'Reels aren’t available on this site yet',
          'details': <String, Object>{'capability': ?capability},
        },
      },
    ),
  );
}

void main() {
  group('Capabilities', () {
    test('every part is on by default', () {
      for (final capability in Capability.values) {
        expect(Capabilities.all.has(capability), isTrue, reason: '$capability');
      }
    });

    test('reads the six flags the server sends', () {
      final capabilities = Capabilities.fromJson(const <String, dynamic>{
        'uploads_images': true,
        'uploads_video': false,
        'reels': false,
        'live': false,
        'ads_media': true,
        'realtime': false,
      });
      expect(capabilities.uploadsImages, isTrue);
      expect(capabilities.uploadsVideo, isFalse);
      expect(capabilities.reels, isFalse);
      expect(capabilities.live, isFalse);
      expect(capabilities.adsMedia, isTrue);
      expect(capabilities.realtime, isFalse);
      expect(capabilities.has(Capability.reels), isFalse);
      expect(capabilities.has(Capability.adsMedia), isTrue);
    });

    test('only an explicit false turns a part off', () {
      final capabilities = Capabilities.fromJson(const <String, dynamic>{
        'reels': 'no',
        'live': null,
      });
      expect(
        capabilities,
        const Capabilities(tryOnRender: false, bodyViews: false),
      );
    });

    test('the renders are on only where the server says true', () {
      // A server that predates them serves no render: a missing key is off.
      final none = Capabilities.fromJson(const <String, dynamic>{});
      expect(none.has(Capability.tryOnRender), isFalse);
      expect(none.has(Capability.bodyViews), isFalse);
      final served = Capabilities.fromJson(const <String, dynamic>{
        'try_on_render': true,
        'body_views': true,
      });
      expect(served.has(Capability.tryOnRender), isTrue);
      expect(served.has(Capability.bodyViews), isTrue);
      final off = Capabilities.fromJson(const <String, dynamic>{
        'try_on_render': 'yes',
        'body_views': false,
      });
      expect(off.tryOnRender, isFalse);
      expect(off.bodyViews, isFalse);
    });

    test('the wire names are the report keys', () {
      expect(
        Capability.values.map((c) => c.wire),
        <String>[
          'uploads_images',
          'uploads_video',
          'reels',
          'live',
          'ads_media',
          'realtime',
          'try_on_render',
          'body_views',
        ],
      );
    });
  });

  group('fetchCapabilities', () {
    test('reads the report from the server', () async {
      final adapter = _Adapter(
        (_) => _json(<String, bool>{
          'uploads_images': true,
          'uploads_video': true,
          'reels': false,
          'live': false,
          'ads_media': true,
          'realtime': false,
        }),
      );
      final dio = Dio()..httpClientAdapter = adapter;
      final capabilities = await fetchCapabilities(dio);
      expect(adapter.paths, <String>['/api/v1/capabilities']);
      expect(capabilities.reels, isFalse);
      expect(capabilities.live, isFalse);
      expect(capabilities.uploadsImages, isTrue);
    });

    test('leaves every part on when the server answers an error', () async {
      final dio = Dio()
        ..httpClientAdapter = _Adapter(
          (_) => _json(<String, String>{'error': 'x'}, 500),
        );
      expect(await fetchCapabilities(dio), Capabilities.all);
    });

    test('leaves every part on when the body is empty', () async {
      final dio = Dio()
        ..httpClientAdapter = _Adapter(
          (_) => ResponseBody.fromString('', 200),
        );
      expect(await fetchCapabilities(dio), Capabilities.all);
    });
  });

  group('isCapabilityUnavailable', () {
    test('recognises the typed refusal and the part it names', () {
      final error = _refusal('capability_unavailable', capability: 'reels');
      expect(isCapabilityUnavailable(error), isTrue);
      expect(isCapabilityUnavailable(error, Capability.reels), isTrue);
      expect(isCapabilityUnavailable(error, Capability.live), isFalse);
    });

    test('is not fooled by another refusal or another error', () {
      expect(
        isCapabilityUnavailable(_refusal('service_unavailable')),
        isFalse,
      );
      expect(isCapabilityUnavailable(StateError('x')), isFalse);
    });
  });
}
