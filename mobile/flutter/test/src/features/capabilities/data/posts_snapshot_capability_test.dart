import 'package:apparule/src/app/di.dart';
import 'package:apparule/src/app/prod_overrides.dart';
import 'package:apparule/src/core/data/api_client.dart';
import 'package:apparule/src/features/capabilities/data/capabilities.dart';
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

  group('Capabilities.postsSnapshot', () {
    test("today's report has no posts_snapshot: posts take none", () {
      expect(Capabilities.fromJson(_todaysReport).postsSnapshot, isFalse);
    });

    test('only posts_snapshot: true turns it on', () {
      for (final (value, expected) in <(Object?, bool)>[
        (true, true),
        (false, false),
        ('true', false),
        (1, false),
        (null, false),
      ]) {
        expect(
          Capabilities.fromJson(<String, dynamic>{
            ..._todaysReport,
            'posts_snapshot': value,
          }).postsSnapshot,
          expected,
          reason: '$value',
        );
      }
    });

    test('the other parts still read a missing key as on', () {
      final report = Capabilities.fromJson(const <String, dynamic>{
        'posts_snapshot': true,
      });
      for (final capability in Capability.values) {
        expect(report.has(capability), isTrue, reason: capability.wire);
      }
      expect(Capabilities.all.postsSnapshot, isFalse);
    });
  });

  group('postsSnapshotAllowed', () {
    test('nothing is offered while loading or after a failed read', () {
      expect(postsSnapshotAllowed(const AsyncLoading<Capabilities>()), isFalse);
      expect(
        postsSnapshotAllowed(
          AsyncError<Capabilities>(StateError('down'), StackTrace.empty),
        ),
        isFalse,
      );
      // fetchCapabilities answers Capabilities.all when the server is down.
      expect(postsSnapshotAllowed(const AsyncData(Capabilities.all)), isFalse);
    });

    test('a report that says posts_snapshot: true offers it', () {
      expect(
        postsSnapshotAllowed(
          const AsyncData(Capabilities(postsSnapshot: true)),
        ),
        isTrue,
      );
    });
  });

  group('postsSnapshotAllowedProvider', () {
    test('the fakes keep the toggle', () {
      final container = ProviderContainer(overrides: fakeRepositoryOverrides());
      addTearDown(container.dispose);

      expect(container.read(postsSnapshotAllowedProvider), isTrue);
    });

    test('a store build reads the one capabilities report, which says no '
        'today', () async {
      final stub = server((_, _) => stubJson(200, _todaysReport));
      final container = ProviderContainer(
        overrides: [
          apiClientProvider.overrideWithValue(stub.dio),
          ...prodOverrides(apiUrl: storeApiUrl),
        ],
      );
      addTearDown(container.dispose);
      container.listen(postsSnapshotAllowedProvider, (_, _) {});

      expect(container.read(postsSnapshotAllowedProvider), isFalse);
      await container.read(capabilitiesProvider.future);
      await container.read(capabilitiesProvider.future);
      expect(container.read(postsSnapshotAllowedProvider), isFalse);
      // One read of the report serves every gate: no second request.
      expect(stub.adapter.requests.map((r) => r.options.path), <String>[
        '/api/v1/capabilities',
      ]);
    });

    test('a store build offers it once the server reports it', () async {
      final stub = server(
        (_, _) => stubJson(200, <String, Object>{
          ..._todaysReport,
          'posts_snapshot': true,
        }),
      );
      final container = ProviderContainer(
        overrides: [
          apiClientProvider.overrideWithValue(stub.dio),
          ...prodOverrides(apiUrl: storeApiUrl),
        ],
      );
      addTearDown(container.dispose);
      container.listen(postsSnapshotAllowedProvider, (_, _) {});

      await container.read(capabilitiesProvider.future);
      expect(container.read(postsSnapshotAllowedProvider), isTrue);
    });

    test('a store build that cannot read the report offers none', () async {
      final stub = server(
        (_, _) => stubJson(503, <String, String>{'error': 'unavailable'}),
      );
      final container = ProviderContainer(
        overrides: [
          apiClientProvider.overrideWithValue(stub.dio),
          ...prodOverrides(apiUrl: storeApiUrl),
        ],
      );
      addTearDown(container.dispose);
      container.listen(postsSnapshotAllowedProvider, (_, _) {});

      await container.read(capabilitiesProvider.future);
      expect(container.read(postsSnapshotAllowedProvider), isFalse);
    });
  });
}
