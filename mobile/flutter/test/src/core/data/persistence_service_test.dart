import 'package:apparule/src/core/data/persistence_service.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _MockSecureStorage extends Mock implements FlutterSecureStorage {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('PersistenceService', () {
    test('session tokens go through secure storage only (§9)', () async {
      final storage = _MockSecureStorage();
      when(
        () => storage.write(
          key: any(named: 'key'),
          value: any(named: 'value'),
        ),
      ).thenAnswer((_) async {});
      when(
        () => storage.read(key: any(named: 'key')),
      ).thenAnswer((_) async => 'token-1');
      when(
        () => storage.delete(key: any(named: 'key')),
      ).thenAnswer((_) async {});

      final service = PersistenceService(secureStorage: storage);
      await service.writeSessionToken('token-1');
      expect(await service.readSessionToken(), 'token-1');
      await service.clearSessionToken();

      verify(
        () => storage.write(key: 'session_token', value: 'token-1'),
      ).called(1);
      verify(() => storage.delete(key: 'session_token')).called(1);
    });

    test('the capture draft lives in secure storage and goes with the '
        'session token, so it never reaches another account', () async {
      final store = <String, String>{};
      final storage = _MockSecureStorage();
      when(
        () => storage.write(
          key: any(named: 'key'),
          value: any(named: 'value'),
        ),
      ).thenAnswer((call) async {
        store[call.namedArguments[#key] as String] =
            call.namedArguments[#value] as String;
      });
      when(
        () => storage.read(key: any(named: 'key')),
      ).thenAnswer((call) async => store[call.namedArguments[#key] as String]);
      when(() => storage.delete(key: any(named: 'key'))).thenAnswer((
        call,
      ) async {
        store.remove(call.namedArguments[#key] as String);
      });
      SharedPreferences.setMockInitialValues(const <String, Object>{});

      final service = PersistenceService(secureStorage: storage);
      await service.writeSessionToken('token-1');
      await service.writeCaptureDraft(
        meta: '{"v":1}',
        front: 'AQI=',
        side: 'Aw==',
      );
      final draft = await service.readCaptureDraft();
      expect(draft.meta, '{"v":1}');
      expect(draft.front, 'AQI=');
      expect(draft.side, 'Aw==');
      // Body photos are never in SharedPreferences.
      final prefs = await SharedPreferences.getInstance();
      expect(
        prefs.getKeys().where((k) => k.contains('capture_draft')),
        isEmpty,
      );

      await service.clearSessionToken();
      final gone = await service.readCaptureDraft();
      expect(gone.meta, isNull);
      expect(gone.front, isNull);
      expect(gone.side, isNull);
      expect(store, isEmpty);
    });

    test('theme preference is the one SharedPreferences concern', () async {
      SharedPreferences.setMockInitialValues(const <String, Object>{});
      final service = PersistenceService(secureStorage: _MockSecureStorage());

      expect(await service.readThemeMode(), isNull);
      await service.writeThemeMode('dark');
      expect(await service.readThemeMode(), 'dark');
    });
  });
}
