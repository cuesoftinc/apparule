import 'package:apparule/src/app/di.dart';
import 'package:apparule/src/app/prod_overrides.dart';
import 'package:apparule/src/core/data/api_client.dart';
import 'package:apparule/src/features/capabilities/data/post_snapshots.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../../../tool/store/prod_env_policy.dart';
import '../../../../helpers/stub_dio.dart';

/// The report api/common answers today (internal/capability Report).
const Map<String, bool> _todaysReport = <String, bool>{
  'uploads_images': true,
  'uploads_video': true,
  'reels': true,
  'live': true,
  'ads_media': true,
  'realtime': true,
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  ({Dio dio, StubAdapter adapter}) server(StubReply reply) {
    final adapter = StubAdapter(reply);
    final dio = Dio(BaseOptions(baseUrl: 'https://api.example.com'))
      ..httpClientAdapter = adapter;
    return (dio: dio, adapter: adapter);
  }

  group('fetchPostsAcceptSnapshot', () {
    test("today's report has no posts_snapshot: posts take none", () async {
      final stub = server((_, _) => stubJson(200, _todaysReport));

      expect(await fetchPostsAcceptSnapshot(stub.dio), isFalse);
      expect(stub.adapter.requests.single.options.path, '/api/v1/capabilities');
    });

    test('only posts_snapshot: true turns it on', () async {
      for (final (value, expected) in <(Object?, bool)>[
        (true, true),
        (false, false),
        ('true', false),
        (1, false),
        (null, false),
      ]) {
        final stub = server(
          (_, _) => stubJson(200, <String, Object?>{
            ..._todaysReport,
            'posts_snapshot': value,
          }),
        );
        expect(
          await fetchPostsAcceptSnapshot(stub.dio),
          expected,
          reason: '$value',
        );
      }
    });

    test('a failed or empty read takes no snapshot', () async {
      for (final reply in <StubReply>[
        (_, _) => stubJson(503, <String, String>{'error': 'unavailable'}),
        (_, _) => stubJson(200, <Object>[]),
        (_, _) => throw const SocketExceptionLike(),
      ]) {
        expect(await fetchPostsAcceptSnapshot(server(reply).dio), isFalse);
      }
    });
  });

  group('postsAcceptSnapshotProvider', () {
    test('the fakes keep the toggle', () async {
      final container = ProviderContainer(overrides: fakeRepositoryOverrides());
      addTearDown(container.dispose);
      container.listen(postsAcceptSnapshotProvider, (_, _) {});

      expect(await container.read(postsAcceptSnapshotProvider.future), isTrue);
    });

    test('a store build asks the server, which says no today', () async {
      final stub = server((_, _) => stubJson(200, _todaysReport));
      final container = ProviderContainer(
        overrides: [
          apiClientProvider.overrideWithValue(stub.dio),
          ...prodOverrides(apiUrl: storeApiUrl),
        ],
      );
      addTearDown(container.dispose);
      container.listen(postsAcceptSnapshotProvider, (_, _) {});

      expect(await container.read(postsAcceptSnapshotProvider.future), isFalse);
      expect(stub.adapter.requests.single.options.path, '/api/v1/capabilities');
    });
  });
}

/// A transport failure below Dio.
class SocketExceptionLike implements Exception {
  const SocketExceptionLike();
}
