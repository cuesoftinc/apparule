import 'dart:convert';
import 'dart:typed_data';

import 'package:apparule/src/features/auth/data/auth_providers.dart';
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

void main() {
  test('reads the three flags from the server', () async {
    final adapter = _Adapter(
      (_) =>
          _json(<String, bool>{'google': true, 'apple': false, 'email': true}),
    );
    final dio = Dio()..httpClientAdapter = adapter;
    final providers = await fetchAuthProviders(dio);
    expect(adapter.paths, <String>['/api/v1/auth/providers']);
    expect(providers.google, isTrue);
    expect(providers.apple, isFalse);
    expect(providers.email, isTrue);
  });

  test(
    'a hidden method stays off even when the server reports it on',
    () async {
      final dio = Dio()
        ..httpClientAdapter = _Adapter(
          (_) => _json(<String, bool>{
            'google': true,
            'apple': true,
            'email': true,
          }),
        );
      final providers = await fetchAuthProviders(dio, hidden: 'Google, apple');
      expect(providers.google, isFalse);
      expect(providers.apple, isFalse);
      expect(providers.email, isTrue);
    },
  );

  test('phone turns on when the server reports a text provider', () async {
    final dio = Dio()
      ..httpClientAdapter = _Adapter(
        (_) => _json(<String, bool>{
          'google': false,
          'apple': false,
          'email': true,
          'phone': true,
        }),
      );
    expect((await fetchAuthProviders(dio)).phone, isTrue);
    expect((await fetchAuthProviders(dio, hidden: 'phone')).phone, isFalse);
  });

  test('phone stays off when the server does not report it', () async {
    final dio = Dio()
      ..httpClientAdapter = _Adapter(
        (_) => _json(<String, bool>{
          'google': true,
          'apple': true,
          'email': true,
          'phone': false,
        }),
      );
    expect((await fetchAuthProviders(dio)).phone, isFalse);
  });

  test('a server error leaves only the emailed code', () async {
    final dio = Dio()
      ..httpClientAdapter = _Adapter((_) => _json(<String, String>{}, 500));
    final providers = await fetchAuthProviders(dio);
    expect(providers.google, isFalse);
    expect(providers.apple, isFalse);
    expect(providers.email, isTrue);
  });

  test(
    'an old server with no such route leaves only the emailed code',
    () async {
      final dio = Dio()
        ..httpClientAdapter = _Adapter((_) => _json(<String, String>{}, 404));
      final providers = await fetchAuthProviders(dio);
      expect(providers.any, isTrue);
      expect(providers.google || providers.apple, isFalse);
    },
  );
}
