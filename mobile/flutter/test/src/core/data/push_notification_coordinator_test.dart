import 'dart:typed_data';

import 'package:apparule/src/core/data/persistence_service.dart';
import 'package:apparule/src/core/data/push_notification_coordinator.dart';
import 'package:apparule/src/core/data/push_notification_service.dart';
import 'package:apparule/src/core/data/push_notification_service_fake.dart';
import 'package:apparule/src/features/auth/data/auth_repository_api.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _MockPersistence extends Mock implements PersistenceService {}

class _RecordingAdapter implements HttpClientAdapter {
  final List<({String method, String path, Object? data})> requests =
      <({String method, String path, Object? data})>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add((
      method: options.method,
      path: options.path,
      data: options.data,
    ));
    return ResponseBody.fromString(
      '',
      204,
      headers: <String, List<String>>{
        Headers.contentTypeHeader: <String>[Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  late Dio dio;
  late _RecordingAdapter adapter;
  late _MockPersistence persistence;

  setUp(() {
    dio = Dio(BaseOptions(baseUrl: 'https://api.test'));
    adapter = _RecordingAdapter();
    dio.httpClientAdapter = adapter;
    persistence = _MockPersistence();

    when(() => persistence.readPushToken()).thenAnswer((_) async => null);
    when(() => persistence.writePushToken(any())).thenAnswer((_) async {});
    when(() => persistence.clearPushToken()).thenAnswer((_) async {});
    when(() => persistence.clearSessionToken()).thenAnswer((_) async {});
  });

  group('device token registration & sign-out removal', () {
    test('registers token via POST /api/v1/me/devices on sign-in', () async {
      final push = PushNotificationServiceFake(
        token: 'fcm:token-123',
        platform: 'android',
      );
      addTearDown(push.dispose);

      final coordinator = PushNotificationCoordinator(
        dio: dio,
        pushService: push,
        persistenceService: persistence,
      );
      addTearDown(coordinator.dispose);

      await coordinator.startForSignedInUser();

      expect(adapter.requests, hasLength(1));
      expect(adapter.requests.first.method, 'POST');
      expect(adapter.requests.first.path, '/api/v1/me/devices');
      expect(adapter.requests.first.data, <String, dynamic>{
        'token': 'fcm:token-123',
        'platform': 'android',
      });
      verify(() => persistence.writePushToken('fcm:token-123')).called(1);
    });

    test('removes token via DELETE /api/v1/me/devices/{token}', () async {
      when(
        () => persistence.readPushToken(),
      ).thenAnswer((_) async => 'fcm:token-abc');

      final push = PushNotificationServiceFake();
      addTearDown(push.dispose);

      final coordinator = PushNotificationCoordinator(
        dio: dio,
        pushService: push,
        persistenceService: persistence,
      );
      addTearDown(coordinator.dispose);

      await coordinator.unregisterCurrentDevice();

      expect(adapter.requests, hasLength(1));
      expect(adapter.requests.first.method, 'DELETE');
      expect(
        adapter.requests.first.path,
        '/api/v1/me/devices/fcm%3Atoken-abc',
      );
      verify(() => persistence.clearPushToken()).called(1);
    });

    test('rotates device token on onTokenRefresh', () async {
      final push = PushNotificationServiceFake(
        token: 'token-old',
        platform: 'ios',
      );
      addTearDown(push.dispose);

      final coordinator = PushNotificationCoordinator(
        dio: dio,
        pushService: push,
        persistenceService: persistence,
      );
      addTearDown(coordinator.dispose);

      await coordinator.startForSignedInUser();
      push.emitTokenRefresh('token-new');
      await pumpEventQueue();

      expect(adapter.requests, hasLength(3));
      expect(adapter.requests[0].method, 'POST');
      expect(adapter.requests[1].method, 'DELETE');
      expect(adapter.requests[1].path, '/api/v1/me/devices/token-old');
      expect(adapter.requests[2].method, 'POST');
      expect(adapter.requests[2].data, <String, dynamic>{
        'token': 'token-new',
        'platform': 'ios',
      });
    });

    test(
      'AuthRepositoryApi.signOut unregisters device BEFORE logout',
      () async {
        final callOrder = <String>[];
        when(
          () => persistence.readPushToken(),
        ).thenAnswer((_) async => 'tok-1');
        when(() => persistence.clearSessionToken()).thenAnswer((_) async {
          callOrder.add('clearSessionToken');
        });

        final push = PushNotificationServiceFake();
        addTearDown(push.dispose);

        final coordinator = PushNotificationCoordinator(
          dio: dio,
          pushService: push,
          persistenceService: persistence,
        );
        addTearDown(coordinator.dispose);

        final auth = AuthRepositoryApi(
          dio: dio,
          persistenceService: persistence,
          onBeforeSignOut: () async {
            callOrder.add('unregisterDevice');
            await coordinator.unregisterCurrentDevice();
          },
        );

        await auth.signOut();

        expect(callOrder, <String>['unregisterDevice', 'clearSessionToken']);
        expect(adapter.requests[0].method, 'DELETE');
        expect(adapter.requests[0].path, '/api/v1/me/devices/tok-1');
        expect(adapter.requests[1].method, 'POST');
        expect(adapter.requests[1].path, '/api/v1/auth/logout');
      },
    );
  });

  group('deep-links (C8 orders, C14 payouts) & silent capture refresh', () {
    test('order pushes deep-link to C8 (/orders/:id)', () {
      expect(
        resolvePushRoute(
          PushMessage.fromData(const <String, dynamic>{
            'kind': 'quote',
            'ref_kind': 'request',
            'ref_id': 'req-42',
          }),
        ),
        '/orders/req-42',
      );
      expect(
        resolvePushRoute(
          PushMessage.fromData(const <String, dynamic>{
            'kind': 'status_change',
            'ref_kind': 'request',
            'ref_id': 'req-99',
          }),
        ),
        '/orders/req-99',
      );
    });

    test('payout pushes deep-link to C14 (/earnings)', () {
      expect(
        resolvePushRoute(
          PushMessage.fromData(const <String, dynamic>{
            'kind': 'payout',
            'ref_kind': 'request',
            'ref_id': 'req-7',
          }),
        ),
        '/earnings',
      );
    });

    test('opened order and payout pushes invoke onNavigate', () async {
      final navigated = <String>[];
      final push = PushNotificationServiceFake(
        initialMessage: PushMessage.fromData(const <String, dynamic>{
          'kind': 'quote',
          'ref_kind': 'request',
          'ref_id': 'req-initial',
        }),
      );
      addTearDown(push.dispose);

      final coordinator = PushNotificationCoordinator(
        dio: dio,
        pushService: push,
        persistenceService: persistence,
        onNavigate: navigated.add,
      );
      addTearDown(coordinator.dispose);

      await coordinator.startForSignedInUser();
      push.emitMessageOpenedApp(
        PushMessage.fromData(const <String, dynamic>{'kind': 'payout'}),
      );
      await pumpEventQueue();

      expect(navigated, <String>['/orders/req-initial', '/earnings']);
    });

    test(
      'silent capture push refreshes session without navigating',
      () async {
        final navigated = <String>[];
        final refreshedSessions = <String?>[];
        final push = PushNotificationServiceFake();
        addTearDown(push.dispose);

        final coordinator = PushNotificationCoordinator(
          dio: dio,
          pushService: push,
          persistenceService: persistence,
          onNavigate: navigated.add,
          onCaptureRefresh: refreshedSessions.add,
        );
        addTearDown(coordinator.dispose);

        await coordinator.startForSignedInUser();
        push.emitMessage(
          PushMessage.fromData(const <String, dynamic>{
            'kind': 'capture_result',
            'ref_kind': 'session',
            'ref_id': 'sess-77',
          }),
        );
        await pumpEventQueue();

        expect(navigated, isEmpty);
        expect(refreshedSessions, <String?>['sess-77']);
      },
    );
  });
}
