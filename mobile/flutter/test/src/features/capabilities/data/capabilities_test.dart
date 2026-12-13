import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:apparule/src/core/utils/clock.dart';
import 'package:apparule/src/features/capabilities/data/capabilities.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show TargetPlatform;
import 'package:flutter/widgets.dart' show AppLifecycleState;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart' show Override;

import '../../../../helpers/capabilities_override.dart';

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

    test('reads the seven flags the server sends', () {
      final capabilities = Capabilities.fromJson(const <String, dynamic>{
        'uploads_images': true,
        'uploads_video': false,
        'reels': false,
        'live': false,
        'ads_media': true,
        'realtime': false,
        'buy_promotion': true,
      });
      expect(capabilities.buyPromotion, isTrue);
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
        'buy_promotion': true,
      });
      expect(
        capabilities,
        const Capabilities(
          tryOnRender: false,
          bodyViews: false,
          pressBuyers: false,
        ),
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

    test('buying promotion is on only when the server says true', () {
      for (final body in <Map<String, dynamic>>[
        const <String, dynamic>{},
        const <String, dynamic>{'buy_promotion': false},
        const <String, dynamic>{'buy_promotion': 'yes'},
        const <String, dynamic>{'buy_promotion': null},
      ]) {
        final capabilities = Capabilities.fromJson(body);
        expect(capabilities.buyPromotion, isFalse, reason: '$body');
        expect(capabilities.adsMedia, isTrue, reason: '$body');
      }
      expect(Capability.buyPromotion.failsClosed, isTrue);
      expect(Capability.values.where((c) => c.failsClosed), <Capability>[
        Capability.buyPromotion,
      ]);
    });

    test('a release build names the store it was published through', () {
      expect(storeFor(TargetPlatform.iOS), 'app_store');
      expect(storeFor(TargetPlatform.android), 'play');
      expect(storeFor(TargetPlatform.macOS), isNull);
    });

    test('the wire names are the report keys', () {
      expect(Capability.values.map((c) => c.wire), <String>[
        'uploads_images',
        'uploads_video',
        'reels',
        'live',
        'ads_media',
        'realtime',
        'buy_promotion',
        'try_on_render',
        'body_views',
        'press_buyers',
      ]);
    });

    test('press and buyer accounts are on only where the server says true', () {
      // A server that predates them has no such routes: a missing key is off.
      for (final body in <Map<String, dynamic>>[
        const <String, dynamic>{},
        const <String, dynamic>{'press_buyers': false},
        const <String, dynamic>{'press_buyers': 'yes'},
        const <String, dynamic>{'press_buyers': null},
      ]) {
        final capabilities = Capabilities.fromJson(body);
        expect(capabilities.pressBuyers, isFalse, reason: '$body');
        expect(capabilities.has(Capability.pressBuyers), isFalse);
        expect(capabilities.live, isTrue, reason: '$body');
      }
      final served = Capabilities.fromJson(const <String, dynamic>{
        'press_buyers': true,
      });
      expect(served.has(Capability.pressBuyers), isTrue);
      expect(Capabilities.fromJson(served.toJson()), served);
      expect(Capabilities.all.pressBuyers, isTrue);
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

    test('throws when the server answers an error, so nothing is guessed', () {
      final dio = Dio()
        ..httpClientAdapter = _Adapter(
          (_) => _json(<String, String>{'error': 'x'}, 500),
        );
      expect(fetchCapabilities(dio), throwsA(isA<DioException>()));
    });

    test('throws when the body is empty', () {
      final dio = Dio()
        ..httpClientAdapter = _Adapter((_) => ResponseBody.fromString('', 200));
      expect(fetchCapabilities(dio), throwsA(anything));
    });

    test('a store build names its store; others send no store', () async {
      final sent = <String?>[];
      final dio = Dio()
        ..httpClientAdapter = _Adapter((options) {
          sent.add(options.headers[storeHeader] as String?);
          return _json(<String, bool>{'buy_promotion': false});
        });
      final store = await fetchCapabilities(dio, store: 'app_store');
      await fetchCapabilities(dio);
      await ApiCapabilitiesSource(dio, store: 'play').fetch();
      expect(sent, <String?>['app_store', null, 'play']);
      expect(store.buyPromotion, isFalse);
      expect(storeHeader, 'X-Apparule-Store');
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
      expect(isCapabilityUnavailable(_refusal('service_unavailable')), isFalse);
      expect(isCapabilityUnavailable(StateError('x')), isFalse);
    });
  });

  group('CapabilityReport', () {
    test('reading fails open, making fails closed, while nothing is known', () {
      const report = CapabilityReport();
      for (final capability in Capability.values) {
        expect(
          report.shows(capability),
          !capability.failsClosed,
          reason: '$capability',
        );
        expect(report.allows(capability), isFalse, reason: '$capability');
      }
    });

    test("buying promotion shows only on this session's yes", () {
      // Nothing known, a cached yes, a failed read: no purchase is offered.
      for (final report in <CapabilityReport>[
        const CapabilityReport(),
        const CapabilityReport(known: Capabilities.all, settled: true),
        const CapabilityReport(settled: true),
        const CapabilityReport(
          known: Capabilities(buyPromotion: false),
          confirmed: true,
          settled: true,
        ),
      ]) {
        expect(report.shows(Capability.buyPromotion), isFalse);
        expect(report.allows(Capability.buyPromotion), isFalse);
      }
      const yes = CapabilityReport(
        known: Capabilities.all,
        confirmed: true,
        settled: true,
      );
      expect(yes.shows(Capability.buyPromotion), isTrue);
      expect(yes.allows(Capability.buyPromotion), isTrue);
    });

    test('a cached answer is shown but allows nothing new', () {
      const report = CapabilityReport(
        known: Capabilities(reels: false),
        settled: true,
      );
      expect(report.shows(Capability.reels), isFalse);
      expect(report.shows(Capability.live), isTrue);
      expect(report.allows(Capability.live), isFalse);
    });

    test('a confirmed answer allows what is on and nothing else', () {
      const report = CapabilityReport(
        known: Capabilities(reels: false, live: false),
        confirmed: true,
        settled: true,
      );
      expect(report.allows(Capability.reels), isFalse);
      expect(report.allows(Capability.live), isFalse);
      expect(report.allows(Capability.uploadsImages), isTrue);
    });

    test('says a part is off only once the server says so this session', () {
      const off = Capabilities(adsMedia: false);
      CapabilityAnswer answer(CapabilityReport report) =>
          report.answer(Capability.adsMedia);

      expect(answer(const CapabilityReport()), CapabilityAnswer.pending);
      for (final known in <Capabilities?>[null, Capabilities.all, off]) {
        expect(
          answer(CapabilityReport(known: known)),
          CapabilityAnswer.pending,
          reason: '$known, first read running',
        );
        expect(
          answer(CapabilityReport(known: known, settled: true)),
          CapabilityAnswer.unreachable,
          reason: '$known, read failed',
        );
        expect(
          answer(CapabilityReport(known: known, settled: true, reading: true)),
          CapabilityAnswer.pending,
          reason: '$known, Try Again running',
        );
      }
      expect(answer(CapabilityReport.everything), CapabilityAnswer.on);
      expect(
        answer(
          const CapabilityReport(known: off, confirmed: true, settled: true),
        ),
        CapabilityAnswer.off,
      );
      expect(
        answer(
          const CapabilityReport(
            known: off,
            confirmed: true,
            settled: true,
            reading: true,
          ),
        ),
        CapabilityAnswer.off,
        reason: 'a refresh under an answer keeps it',
      );
    });
  });

  group('capabilitiesProvider', () {
    testWidgets('a read that does not answer in time fails, and Try Again '
        'reads anew', (tester) async {
      final source = ScriptedCapabilitiesSource();
      final container = _container(source);
      await tester.pump();
      await tester.pump();
      expect(source.reads, hasLength(1));
      var report = container.read(capabilitiesProvider);
      expect(report.reading, isTrue);
      expect(report.answer(Capability.reels), CapabilityAnswer.pending);

      await tester.pump(CapabilitiesController.readTimeout);
      await tester.pump();
      report = container.read(capabilitiesProvider);
      expect(report.settled, isTrue);
      expect(report.reading, isFalse);
      expect(report.answer(Capability.reels), CapabilityAnswer.unreachable);

      unawaited(container.read(capabilitiesProvider.notifier).refresh());
      await tester.pump();
      expect(source.reads, hasLength(2));
      expect(
        container.read(capabilitiesProvider).answer(Capability.reels),
        CapabilityAnswer.pending,
      );
      // The first read's late answer is not taken.
      source.reads.first.complete(const Capabilities(reels: false));
      source.reads.last.complete(Capabilities.all);
      await tester.pump();
      await tester.pump();
      report = container.read(capabilitiesProvider);
      expect(report.answer(Capability.reels), CapabilityAnswer.on);
      expect(report.reading, isFalse);
      container.dispose();
    });

    testWidgets('a first read that fails fast is tried again before the retry '
        'state shows', (tester) async {
      final source = _FlakySource(failures: 2);
      final container = _container(source);
      await tester.pump();
      await tester.pump();
      expect(container.read(capabilitiesProvider).settled, isFalse);

      await tester.pump(CapabilitiesController.firstReadRetries[0]);
      await tester.pump(CapabilitiesController.firstReadRetries[1]);
      await tester.pump();
      final report = container.read(capabilitiesProvider);
      expect(source.fetches, 3);
      expect(report.confirmed, isTrue);
      expect(report.answer(Capability.reels), CapabilityAnswer.on);
      container.dispose();
    });

    testWidgets('Try Again while a read runs joins it', (tester) async {
      final source = ScriptedCapabilitiesSource();
      final container = _container(source);
      await tester.pump();
      await tester.pump();
      unawaited(container.read(capabilitiesProvider.notifier).refresh());
      await tester.pump();
      expect(source.reads, hasLength(1));
      source.reads.single.complete(Capabilities.all);
      await tester.pump();
      expect(container.read(capabilitiesProvider).confirmed, isTrue);
      container.dispose();
    });

    test('every part is on and answered with no source (the fakes)', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      expect(container.read(capabilitiesProvider), CapabilityReport.everything);
    });

    testWidgets('opens on the cached answer, then takes the server answer', (
      tester,
    ) async {
      final source = _Source(
        cached: const Capabilities(reels: false),
        answers: <Capabilities>[const Capabilities(live: false)],
      );
      final container = _container(source);
      expect(container.read(capabilitiesProvider).settled, isFalse);
      await tester.pump();
      await tester.pump();
      final report = container.read(capabilitiesProvider);
      expect(report.confirmed, isTrue);
      expect(report.known, const Capabilities(live: false));
      expect(source.written, <Capabilities>[const Capabilities(live: false)]);
      container.dispose();
    });

    testWidgets('a failed read keeps the cache and allows nothing new', (
      tester,
    ) async {
      final source = _Source(
        cached: const Capabilities(live: false),
        answers: const <Capabilities>[],
      );
      final container = _container(source);
      await tester.pump();
      await tester.pump();
      final report = container.read(capabilitiesProvider);
      expect(report.settled, isTrue);
      expect(report.confirmed, isFalse);
      expect(report.shows(Capability.live), isFalse);
      expect(report.shows(Capability.reels), isTrue);
      expect(report.allows(Capability.reels), isFalse);
      container.dispose();
    });

    testWidgets('a part the server turns on appears at the next refresh', (
      tester,
    ) async {
      final source = _Source(
        answers: <Capabilities>[
          const Capabilities(reels: false, live: false),
          Capabilities.all,
        ],
      );
      final container = _container(source);
      await tester.pump();
      await tester.pump();
      expect(
        container.read(capabilitiesProvider).shows(Capability.reels),
        isFalse,
      );
      await tester.pump(source.refreshEvery);
      await tester.pump();
      final report = container.read(capabilitiesProvider);
      expect(report.shows(Capability.reels), isTrue);
      expect(report.allows(Capability.live), isTrue);
      expect(source.fetches, 2);
      container.dispose();
    });

    testWidgets('a return to the app reads again once the answer is stale', (
      tester,
    ) async {
      final source = _Source(
        answers: <Capabilities>[
          const Capabilities(live: false),
          Capabilities.all,
        ],
        refreshEvery: const Duration(hours: 1),
      );
      var now = DateTime(2026, 12, 7, 9);
      final container = _container(source, clock: () => now);
      await tester.pump();
      await tester.pump();
      expect(source.fetches, 1);
      // A quick return reads nothing (the server caches for a minute).
      now = now.add(const Duration(seconds: 20));
      _leaveAndReturn(tester);
      await tester.pump();
      expect(source.fetches, 1);
      now = now.add(CapabilitiesController.resumeAfter);
      _leaveAndReturn(tester);
      await tester.pump();
      await tester.pump();
      expect(source.fetches, 2);
      expect(
        container.read(capabilitiesProvider).shows(Capability.live),
        isTrue,
      );
      container.dispose();
    });
  });
}

/// The app goes to the background and comes back, one state at a time.
void _leaveAndReturn(WidgetTester tester) {
  <AppLifecycleState>[
    AppLifecycleState.inactive,
    AppLifecycleState.hidden,
    AppLifecycleState.paused,
    AppLifecycleState.hidden,
    AppLifecycleState.inactive,
    AppLifecycleState.resumed,
  ].forEach(tester.binding.handleAppLifecycleStateChanged);
}

ProviderContainer _container(
  CapabilitiesSource source, {
  DateTime Function()? clock,
}) {
  return ProviderContainer(
    overrides: <Override>[
      capabilitiesSourceProvider.overrideWithValue(source),
      if (clock != null) clockProvider.overrideWithValue(clock),
    ],
  )..listen(capabilitiesProvider, (_, _) {});
}

class _Source implements CapabilitiesSource {
  _Source({
    required this.answers,
    this.cached,
    this.refreshEvery = const Duration(minutes: 5),
  });

  final List<Capabilities> answers;
  final Capabilities? cached;
  final List<Capabilities> written = <Capabilities>[];
  int fetches = 0;

  @override
  final Duration refreshEvery;

  @override
  Future<Capabilities> fetch() async {
    final index = fetches++;
    if (index >= answers.length) throw StateError('offline');
    return answers[index];
  }

  @override
  Future<Capabilities?> readCached() async => cached;

  @override
  Future<void> writeCached(Capabilities capabilities) async =>
      written.add(capabilities);
}

class _FlakySource implements CapabilitiesSource {
  _FlakySource({required this.failures});

  final int failures;
  int fetches = 0;

  @override
  Duration get refreshEvery => const Duration(minutes: 5);

  @override
  Future<Capabilities> fetch() async {
    if (fetches++ < failures) throw StateError('network not up yet');
    return Capabilities.all;
  }

  @override
  Future<Capabilities?> readCached() async => null;

  @override
  Future<void> writeCached(Capabilities capabilities) async {}
}
