import 'package:apparule/src/features/auth/data/app_integrity.dart';
import 'package:apparule/src/features/auth/data/play_integrity.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

// PlayIntegrity over a mocked platform channel: every outcome the phone can
// meet becomes a token or an error name, never an exception.

const _channel = MethodChannel('test/play_integrity');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final calls = <MethodCall>[];

  void answer(Future<Object?> Function(MethodCall call) handler) {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_channel, (call) {
          calls.add(call);
          return handler(call);
        });
  }

  setUp(calls.clear);
  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_channel, null);
  });

  PlayIntegrity build({
    String project = '761227574628',
    Duration timeout = const Duration(seconds: 1),
  }) => PlayIntegrity(
    cloudProjectNumber: project,
    channel: _channel,
    timeout: timeout,
  );

  test('names the android platform', () {
    expect(build().platform, 'android');
  });

  test(
    'asks Play for a token bound to the request hash of the binding',
    () async {
      answer((_) async => 'play-token');
      final proof = await build().proveCodeRequest('binding-1');
      expect(proof, isA<IntegrityToken>());
      expect((proof as IntegrityToken).token, 'play-token');
      expect(calls.single.method, 'request');
      expect(calls.single.arguments, {
        'cloudProjectNumber': 761227574628,
        'requestHash': integrityRequestHash(emailCodeProofPurpose, 'binding-1'),
      });
    },
  );

  test('a different binding asks for a different request hash', () async {
    answer((_) async => 'play-token');
    final integrity = build();
    await integrity.proveCodeRequest('one');
    await integrity.proveCodeRequest('two');
    final hashes = calls.map((c) => (c.arguments as Map)['requestHash']);
    expect(hashes.toSet(), hasLength(2));
  });

  test('no project number is NOT_CONFIGURED and asks Play nothing', () async {
    answer((_) async => 'play-token');
    final proof = await build(project: '').proveCodeRequest('b');
    expect((proof as IntegrityError).code, integrityNotConfigured);
    expect(calls, isEmpty);
  });

  test('a project number that is not a number is NOT_CONFIGURED', () async {
    answer((_) async => 'play-token');
    expect(
      ((await build(project: 'abc').proveCodeRequest('b')) as IntegrityError)
          .code,
      integrityNotConfigured,
    );
  });

  test('an empty answer is NO_TOKEN', () async {
    answer((_) async => '');
    expect(
      ((await build().proveCodeRequest('b')) as IntegrityError).code,
      'NO_TOKEN',
    );
  });

  test('a Play error is its name', () async {
    answer((_) async => throw PlatformException(code: 'NETWORK_ERROR'));
    expect(
      ((await build().proveCodeRequest('b')) as IntegrityError).code,
      'NETWORK_ERROR',
    );
  });

  test('a phone with no channel is CHANNEL_UNAVAILABLE', () async {
    answer((_) async => throw MissingPluginException());
    expect(
      ((await build().proveCodeRequest('b')) as IntegrityError).code,
      'CHANNEL_UNAVAILABLE',
    );
  });

  test('a silent Play is TIMEOUT', () async {
    answer((_) => Future<Object?>.delayed(const Duration(seconds: 5)));
    final proof = await build(
      timeout: const Duration(milliseconds: 20),
    ).proveCodeRequest('b');
    expect((proof as IntegrityError).code, integrityTimeout);
  });

  test('prepare warms Play up and never throws', () async {
    answer((_) async => throw PlatformException(code: 'X'));
    await build().prepare();
    expect(calls.single.method, 'prepare');
  });

  test('prepare with no project number asks Play nothing', () async {
    answer((_) async => null);
    await build(project: '').prepare();
    expect(calls, isEmpty);
  });
}
