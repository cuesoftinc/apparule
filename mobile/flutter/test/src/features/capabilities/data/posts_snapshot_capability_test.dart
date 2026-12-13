import 'package:apparule/src/app/di.dart';
import 'package:apparule/src/app/prod_overrides.dart';
import 'package:apparule/src/core/data/api_client.dart';
import 'package:apparule/src/features/capabilities/data/capabilities.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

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

  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));

  /// A store build's container (prodOverrides) talking to [dio].
  ProviderContainer store(Dio dio) {
    final container = ProviderContainer(
      overrides: [
        apiClientProvider.overrideWithValue(dio),
        ...prodOverrides(apiUrl: storeApiUrl),
      ],
    );
    addTearDown(container.dispose);
    container.listen(capabilitiesProvider, (_, _) {});
    return container;
  }

  /// Lets the report's read land and every reader settle.
  Future<void> answered(StubAdapter adapter) async {
    for (var i = 0; i < 100 && adapter.requests.isEmpty; i++) {
      await Future<void>.delayed(Duration.zero);
    }
    for (var i = 0; i < 20; i++) {
      await Future<void>.delayed(Duration.zero);
    }
    expect(adapter.requests, isNotEmpty, reason: 'the report was read');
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

    test('the other parts still read a missing key as they did', () {
      final report = Capabilities.fromJson(const <String, dynamic>{
        'posts_snapshot': true,
      });
      // The renders and buying promotion are on only where the server says
      // so; the rest stay on.
      const renders = <Capability>{
        Capability.buyPromotion,
        Capability.tryOnRender,
        Capability.bodyViews,
        Capability.pressBuyers,
      };
      for (final capability in Capability.values) {
        expect(
          report.has(capability),
          !renders.contains(capability),
          reason: capability.wire,
        );
      }
      expect(Capabilities.all.postsSnapshot, isFalse);
    });

    test('the cached answer keeps it', () {
      const on = Capabilities(postsSnapshot: true);
      expect(Capabilities.fromJson(on.toJson()), on);
      expect(
        Capabilities.fromJson(Capabilities.all.toJson()).postsSnapshot,
        isFalse,
      );
    });
  });

  group('CapabilityReport.allowsPostsSnapshot', () {
    test('only an answer this session that says so offers it', () {
      const on = Capabilities(postsSnapshot: true);
      expect(
        const CapabilityReport(known: on, confirmed: true).allowsPostsSnapshot,
        isTrue,
      );
      // A cached answer, no answer, or an answer without it: none.
      expect(const CapabilityReport(known: on).allowsPostsSnapshot, isFalse);
      expect(
        const CapabilityReport(confirmed: true).allowsPostsSnapshot,
        isFalse,
      );
      expect(
        const CapabilityReport(
          known: Capabilities.all,
          confirmed: true,
        ).allowsPostsSnapshot,
        isFalse,
      );
    });
  });

  group("the composer's snapshot gate", () {
    test('the fakes keep the toggle', () {
      final container = ProviderContainer(overrides: fakeRepositoryOverrides());
      addTearDown(container.dispose);

      expect(container.read(capabilitiesProvider).allowsPostsSnapshot, isTrue);
    });

    test('a store build reads the one capabilities report, which says no '
        'today', () async {
      final stub = server((_, _) => stubJson(200, _todaysReport));
      final container = store(stub.dio);

      // Nothing is offered while the report is read.
      expect(container.read(capabilitiesProvider).allowsPostsSnapshot, isFalse);
      await answered(stub.adapter);
      expect(container.read(capabilitiesProvider).allowsPostsSnapshot, isFalse);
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
      final container = store(stub.dio);

      await answered(stub.adapter);
      expect(container.read(capabilitiesProvider).allowsPostsSnapshot, isTrue);
    });

    test('a store build that cannot read the report offers none', () async {
      final stub = server(
        (_, _) => stubJson(503, <String, String>{'error': 'unavailable'}),
      );
      final container = store(stub.dio);

      await answered(stub.adapter);
      expect(container.read(capabilitiesProvider).allowsPostsSnapshot, isFalse);
    });
  });
}
