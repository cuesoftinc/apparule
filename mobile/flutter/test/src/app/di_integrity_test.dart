import 'dart:convert';

import 'package:apparule/src/app/di.dart';
import 'package:apparule/src/core/data/api_client.dart';
import 'package:apparule/src/core/data/persistence_service.dart';
import 'package:apparule/src/features/auth/data/auth_repository.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

// The real auth override carries the device check: the emailed-code request
// leaves with a proof naming the platform, which only happens when the
// override hands the repository its integrity.

class _MockPersistenceService extends Mock implements PersistenceService {}

class _Adapter implements HttpClientAdapter {
  final List<String> bodies = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final bytes = <int>[
      if (requestStream != null)
        for (final chunk in await requestStream.toList()) ...chunk,
    ];
    bodies.add(utf8.decode(bytes));
    return ResponseBody.fromString(
      jsonEncode({'expires_in': 600, 'resend_after': 30}),
      202,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  tearDown(() => debugDefaultTargetPlatformOverride = null);

  test('the real auth override sends the device check proof', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    final adapter = _Adapter();
    final dio = Dio()..httpClientAdapter = adapter;
    final container = ProviderContainer(
      overrides: [
        apiClientProvider.overrideWithValue(dio),
        persistenceServiceProvider.overrideWithValue(
          _MockPersistenceService(),
        ),
        apiAuthRepositoryOverride(),
      ],
    );
    addTearDown(container.dispose);

    await container
        .read(authRepositoryProvider)
        .requestEmailCode('kiki@example.com');

    final body = jsonDecode(adapter.bodies.single) as Map<String, dynamic>;
    expect((body['proof'] as Map)['platform'], 'android');
  });
}
