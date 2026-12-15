import 'dart:async';

import 'package:apparule/src/features/push/data/device_repository.dart';
import 'package:apparule/src/features/push/data/device_repository_fake.dart';
import 'package:apparule/src/features/push/data/push_registrar.dart';
import 'package:apparule/src/features/push/data/push_service.dart';
import 'package:apparule/src/features/push/data/push_service_fake.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';

/// Holds each registration until the test lets it through.
class _SlowDevices extends DeviceRepositoryFake {
  int calls = 0;
  final Completer<void> gate = Completer<void>();

  @override
  Future<void> register(String token, {required String platform}) async {
    calls++;
    await gate.future;
    return super.register(token, platform: platform);
  }
}

class _FailingDevices extends DeviceRepositoryFake {
  bool fail = true;

  @override
  Future<void> register(String token, {required String platform}) async {
    if (fail) throw StateError('offline');
    return super.register(token, platform: platform);
  }
}

void main() {
  late PushServiceFake service;
  late DeviceRepositoryFake devices;

  PushRegistrar build({PushService? with_, DeviceRepository? repo}) =>
      PushRegistrar(
        service: with_ ?? service,
        devices: repo ?? devices,
        platform: () => 'ios',
      );

  setUp(() {
    service = PushServiceFake();
    devices = DeviceRepositoryFake();
  });

  test('a person who said no is not asked again at the next launch', () async {
    var declined = false; // the saved answer, shared by both launches
    PushRegistrar launch() => PushRegistrar(
      service: service,
      devices: devices,
      platform: () => 'ios',
      readDeclined: () async => declined,
      writeDeclined: () async => declined = true,
    );
    service.granted = false;

    await launch().start();
    await launch().start();

    expect(service.permissionAsks, 1);
    expect(declined, isTrue);
    expect(devices.registered, isEmpty);
  });

  test(
    'permission turned on in system settings registers without asking',
    () async {
      final registrar = PushRegistrar(
        service: service..permissionAsks = 1,
        devices: devices,
        platform: () => 'ios',
        readDeclined: () async => true,
        writeDeclined: () async {},
      );

      await registrar.start();

      expect(service.permissionAsks, 1);
      expect(registrar.registeredToken, 'fake-device-token');
    },
  );

  test(
    'start asks permission and registers the token with the platform',
    () async {
      final registrar = build();

      await registrar.start();

      expect(service.permissionAsks, 1);
      expect(devices.registered, <String, String>{'fake-device-token': 'ios'});
      expect(registrar.registeredToken, 'fake-device-token');
    },
  );

  test('a token reported again while it registers is sent once', () async {
    final slow = _SlowDevices();
    final registrar = build(repo: slow);

    final started = registrar.start();
    await pumpEventQueue();
    final again = registrar.register('fake-device-token');
    slow.gate.complete();
    await Future.wait(<Future<void>>[started, again]);

    expect(slow.calls, 1);
    expect(registrar.registeredToken, 'fake-device-token');
  });

  test('a denied permission registers nothing', () async {
    service.granted = false;

    await build().start();

    expect(devices.registered, isEmpty);
  });

  test('a build with no push asks for nothing', () async {
    await build(with_: const PushServiceOff()).start();

    expect(devices.registered, isEmpty);
  });

  test('a rotated token replaces nothing twice and registers once', () async {
    final registrar = build();
    await registrar.start();

    await registrar.register('fake-device-token');
    await registrar.register('token-2');

    expect(
      devices.registered.keys,
      containsAll(<String>['fake-device-token', 'token-2']),
    );
    expect(registrar.registeredToken, 'token-2');
  });

  test(
    'a failed registration is retried by the next call, never thrown',
    () async {
      final flaky = _FailingDevices();
      final registrar = build(repo: flaky);

      await registrar.start();
      expect(registrar.registeredToken, isNull);

      flaky.fail = false;
      await registrar.start();
      expect(flaky.registered.keys, <String>['fake-device-token']);
    },
  );

  test('a refused registration is retried after the delays, then stops', () {
    fakeAsync((async) {
      final flaky = _FailingDevices();
      final registrar = PushRegistrar(
        service: service,
        devices: flaky,
        platform: () => 'ios',
        retryDelays: const <Duration>[
          Duration(seconds: 5),
          Duration(seconds: 30),
        ],
      );

      unawaited(registrar.start());
      async.flushMicrotasks();
      expect(registrar.registeredToken, isNull);

      flaky.fail = false;
      async
        ..elapse(const Duration(seconds: 5))
        ..flushMicrotasks();
      expect(registrar.registeredToken, 'fake-device-token');
      expect(flaky.registered.keys, <String>['fake-device-token']);

      // Nothing is left to retry once it is registered.
      async.elapse(const Duration(minutes: 5));
      expect(flaky.registered.length, 1);
    });
  });

  test('retries stop after the last delay and when the person signs out', () {
    fakeAsync((async) {
      final flaky = _FailingDevices();
      final registrar = PushRegistrar(
        service: service,
        devices: flaky,
        platform: () => 'ios',
        retryDelays: const <Duration>[Duration(seconds: 5)],
      );

      unawaited(registrar.start());
      async
        ..flushMicrotasks()
        ..elapse(const Duration(minutes: 1));
      flaky.fail = false;
      async
        ..elapse(const Duration(minutes: 5))
        ..flushMicrotasks();
      expect(registrar.registeredToken, isNull);

      flaky.fail = true;
      unawaited(registrar.start());
      async.flushMicrotasks();
      expect(async.pendingTimers, hasLength(1));
      unawaited(registrar.forget());
      async.flushMicrotasks();
      expect(async.pendingTimers, isEmpty);
    });
  });

  test('forget drops the token from the account and the platform', () async {
    final registrar = build();
    await registrar.start();

    await registrar.forget();

    expect(devices.registered, isEmpty);
    expect(service.forgotten, 1);
    expect(registrar.registeredToken, isNull);
    // A second sign-out has nothing left to drop.
    await registrar.forget();
    expect(service.forgotten, 1);
  });
}
