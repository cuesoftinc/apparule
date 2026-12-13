import 'dart:convert';

import 'package:apparule/src/features/auth/data/app_attest.dart';
import 'package:apparule/src/features/auth/data/app_integrity.dart';
import 'package:apparule/src/features/auth/data/proof_api.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

// AppAttest over a mocked DCAppAttestService channel and a recording
// ProofApi: the key is made and registered once, every code request carries
// an assertion bound to its binding and a fresh challenge, and every failure
// becomes an error name.

const _channel = MethodChannel('test/app_attest');

class _Api implements ProofApi {
  int _next = 0;
  final List<String> challenges = [];
  final List<({String keyId, String challenge, String attestation})>
  registered = [];
  Exception? registerFails;

  @override
  Future<String> challenge() async {
    final value = 'challenge-${++_next}';
    challenges.add(value);
    return value;
  }

  @override
  Future<void> registerKey({
    required String keyId,
    required String challenge,
    required String attestation,
  }) async {
    final failure = registerFails;
    if (failure != null) throw failure;
    registered.add((
      keyId: keyId,
      challenge: challenge,
      attestation: attestation,
    ));
  }
}

class _Store implements AttestKeyStore {
  String? keyId;

  @override
  Future<String?> read() async => keyId;

  @override
  Future<void> write(String keyId) async => this.keyId = keyId;

  @override
  Future<void> clear() async => keyId = null;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late _Api api;
  late _Store store;
  late List<MethodCall> calls;
  var supported = true;
  Exception? generateAssertionFails;

  void mockChannel() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_channel, (call) async {
          calls.add(call);
          switch (call.method) {
            case 'isSupported':
              return supported;
            case 'generateKey':
              return 'key-1';
            case 'attestKey':
              return Uint8List.fromList([1, 2, 3]);
            case 'generateAssertion':
              final failure = generateAssertionFails;
              if (failure != null) throw failure;
              return Uint8List.fromList([9, 8, 7]);
          }
          throw MissingPluginException();
        });
  }

  setUp(() {
    api = _Api();
    store = _Store();
    calls = [];
    supported = true;
    generateAssertionFails = null;
    mockChannel();
  });
  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_channel, null);
  });

  AppAttest build({Duration timeout = const Duration(seconds: 2)}) =>
      AppAttest(api: api, store: store, channel: _channel, timeout: timeout);

  Iterable<String> methods() => calls.map((c) => c.method);

  test('names the ios platform', () {
    expect(build().platform, 'ios');
  });

  group('the first proof', () {
    test(
      'makes a key, attests it under a challenge and registers it',
      () async {
        final proof = await build().proveCodeRequest('binding-1');

        expect(proof, isA<IntegrityAssertion>());
        expect(api.registered, hasLength(1));
        final registered = api.registered.single;
        expect(registered.keyId, 'key-1');
        expect(registered.challenge, 'challenge-1');
        expect(registered.attestation, base64.encode([1, 2, 3]));
        expect(store.keyId, 'key-1');

        final attest = calls.firstWhere((c) => c.method == 'attestKey');
        expect(
          (attest.arguments as Map)['clientDataHash'],
          attestClientDataHash('challenge-1'),
        );
      },
    );

    test(
      'then signs the code request with a second, fresh challenge',
      () async {
        final proof =
            await build().proveCodeRequest('binding-1') as IntegrityAssertion;

        expect(proof.keyId, 'key-1');
        expect(proof.challenge, 'challenge-2');
        expect(proof.assertion, base64.encode([9, 8, 7]));
        final assertion = calls.firstWhere(
          (c) => c.method == 'generateAssertion',
        );
        expect((assertion.arguments as Map)['keyId'], 'key-1');
        expect(
          (assertion.arguments as Map)['clientDataHash'],
          codeClientDataHash('binding-1', 'challenge-2'),
        );
      },
    );
  });

  group('later proofs', () {
    test('reuse the stored key and register nothing', () async {
      store.keyId = 'key-stored';
      final proof = await build().proveCodeRequest('b') as IntegrityAssertion;

      expect(proof.keyId, 'key-stored');
      expect(api.registered, isEmpty);
      expect(methods(), ['generateAssertion']);
    });

    test('each asks for a new challenge', () async {
      store.keyId = 'key-stored';
      final integrity = build();
      final first = await integrity.proveCodeRequest('b') as IntegrityAssertion;
      final second =
          await integrity.proveCodeRequest('b') as IntegrityAssertion;
      expect(first.challenge, isNot(second.challenge));
    });

    test('two at once make and register one key', () async {
      final integrity = build();
      final proofs = await Future.wait([
        integrity.proveCodeRequest('b'),
        integrity.proveCodeRequest('b'),
      ]);

      expect(proofs, everyElement(isA<IntegrityAssertion>()));
      expect(api.registered, hasLength(1));
      expect(methods().where((m) => m == 'generateKey'), hasLength(1));
    });
  });

  group('failures become error names', () {
    Future<String> codeOf(AppAttest integrity) async =>
        ((await integrity.proveCodeRequest('b')) as IntegrityError).code;

    test('a device without App Attest is UNSUPPORTED', () async {
      supported = false;
      expect(await codeOf(build()), 'UNSUPPORTED');
      expect(api.challenges, isEmpty);
      expect(store.keyId, isNull);
    });

    test('a rejected registration is CLIENT_ERROR and keeps no key', () async {
      api.registerFails = Exception('403');
      expect(await codeOf(build()), 'CLIENT_ERROR');
      expect(store.keyId, isNull);
    });

    test('an Apple error is its name', () async {
      store.keyId = 'key-stored';
      generateAssertionFails = PlatformException(code: 'serverUnavailable');
      expect(await codeOf(build()), 'SERVERUNAVAILABLE');
    });

    test(
      'an invalid key is forgotten, so the next proof makes a new one',
      () async {
        store.keyId = 'key-stored';
        generateAssertionFails = PlatformException(code: 'invalidKey');
        expect(await codeOf(build()), 'INVALIDKEY');
        expect(store.keyId, isNull);
      },
    );

    test('a device with no channel is CHANNEL_UNAVAILABLE', () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(_channel, null);
      expect(await codeOf(build()), 'CHANNEL_UNAVAILABLE');
    });

    test('a silent Apple is TIMEOUT', () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            _channel,
            (_) => Future<Object?>.delayed(const Duration(seconds: 5)),
          );
      final integrity = build(timeout: const Duration(milliseconds: 20));
      expect(await codeOf(integrity), integrityTimeout);
    });
  });

  test('forgetKey drops the stored key', () async {
    store.keyId = 'key-stored';
    await build().forgetKey();
    expect(store.keyId, isNull);
  });

  test('prepare registers the key ahead of the first request', () async {
    await build().prepare();
    expect(store.keyId, 'key-1');
    expect(api.registered, hasLength(1));
  });

  test('prepare never throws when registration fails', () async {
    api.registerFails = Exception('offline');
    await build().prepare();
    expect(store.keyId, isNull);
  });
}
