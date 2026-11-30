import 'dart:convert';
import 'dart:typed_data';

import 'package:apparule/src/features/measurements/domain/measurement_template.dart';
import 'package:apparule/src/features/profile/data/profile_repository_remote.dart';
import 'package:apparule/src/features/profile/domain/profile.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Dio dio;
  late _MockAdapter adapter;
  late ProfileRepositoryRemote repository;
  final fixedNow = DateTime.utc(2026, 7, 22, 12, 0);

  setUp(() {
    dio = Dio(BaseOptions(baseUrl: 'https://api.test'));
    adapter = _MockAdapter();
    dio.httpClientAdapter = adapter;
    repository = ProfileRepositoryRemote(
      dio: dio,
      now: () => fixedNow,
    );
  });

  group('me()', () {
    test('returns null when server responds 401', () async {
      adapter.onGet('/api/v1/me', (options) {
        return ResponseBody.fromString(
          jsonEncode(<String, dynamic>{
            'error': <String, dynamic>{
              'code': 'unauthorized',
              'message': 'No session',
            },
          }),
          401,
          headers: <String, List<String>>{
            Headers.contentTypeHeader: <String>[Headers.jsonContentType],
          },
        );
      });

      final me = await repository.me();
      expect(me, isNull);
    });

    test('returns null when server responds 404', () async {
      adapter.onGet('/api/v1/me', (options) {
        return ResponseBody.fromString(
          jsonEncode(<String, dynamic>{
            'error': <String, dynamic>{
              'code': 'not_found',
              'message': 'Account not found',
            },
          }),
          404,
          headers: <String, List<String>>{
            Headers.contentTypeHeader: <String>[Headers.jsonContentType],
          },
        );
      });

      final me = await repository.me();
      expect(me, isNull);
    });

    test('parses full profile correctly', () async {
      adapter.onGet('/api/v1/me', (options) {
        return ResponseBody.fromString(
          jsonEncode(<String, dynamic>{
            'id': 'acc-kiki',
            'username': 'kiki',
            'display_name': 'Kiki Fashion',
            'email': 'kiki@example.com',
            'bio': 'Sustainable tailor in Lagos',
            'avatar_url': 'https://img.test/avatar.jpg',
            'profile_location': <String, dynamic>{
              'city': 'Lagos',
              'state': 'Lagos',
              'country': 'Nigeria',
            },
            'deletion_state': 'active',
            'measurement_template': 'women',
            'notification_prefs': <String, dynamic>{
              'quotes': true,
              'order_status': true,
              'social': true,
              'payouts': true,
            },
            'privacy_prefs': <String, dynamic>{
              'ai_processing': true,
              'nearby_recommendations': false,
            },
            'consent': <dynamic>[
              <String, dynamic>{
                'document': 'tos',
                'version': '2026-07',
                'accepted_at': '2026-07-20T10:00:00Z',
              },
              <String, dynamic>{
                'document': 'privacy',
                'version': '2026-07',
                'accepted_at': '2026-07-20T10:00:00Z',
              },
            ],
          }),
          200,
          headers: <String, List<String>>{
            Headers.contentTypeHeader: <String>[Headers.jsonContentType],
          },
        );
      });

      final profile = await repository.me();
      expect(profile, isNotNull);
      expect(profile!.id, 'acc-kiki');
      expect(profile.username, 'kiki');
      expect(profile.displayName, 'Kiki Fashion');
      expect(profile.email, 'kiki@example.com');
      expect(profile.bio, 'Sustainable tailor in Lagos');
      expect(profile.avatarUrl, 'https://img.test/avatar.jpg');
      expect(profile.location, isNotNull);
      expect(profile.location!.city, 'Lagos');
      expect(profile.location!.state, 'Lagos');
      expect(profile.location!.country, 'Nigeria');
      expect(profile.deletionPending, isFalse);
      expect(profile.measurementTemplate, MeasurementTemplate.women);
      expect(profile.privacyPrefs.aiProcessing, isTrue);
      expect(profile.privacyPrefs.nearbyRecommendations, isFalse);
      expect(profile.consent, hasLength(2));
      expect(profile.consent.first.document, 'tos');
      expect(profile.consent.first.version, '2026-07');
    });
  });

  group('updateMe()', () {
    test('sends updated display name, bio, and location', () async {
      adapter.onPatch('/api/v1/me', (options) {
        final body = options.data as Map<String, dynamic>;
        expect(body['display_name'], 'Kiki Smith');
        expect(body['bio'], 'New bespoke bio');
        expect(body['profile_location'], <String, dynamic>{
          'city': 'Abuja',
          'state': 'FCT',
          'country': 'Nigeria',
        });

        return ResponseBody.fromString(
          jsonEncode(<String, dynamic>{
            'id': 'acc-kiki',
            'username': 'kiki',
            'display_name': body['display_name'],
            'email': 'kiki@example.com',
            'bio': body['bio'],
            'profile_location': body['profile_location'],
          }),
          200,
          headers: <String, List<String>>{
            Headers.contentTypeHeader: <String>[Headers.jsonContentType],
          },
        );
      });

      final updated = await repository.updateMe(
        displayName: 'Kiki Smith',
        bio: 'New bespoke bio',
        location: const ProfileLocation(
          city: 'Abuja',
          state: 'FCT',
          country: 'Nigeria',
        ),
      );

      expect(updated.displayName, 'Kiki Smith');
      expect(updated.bio, 'New bespoke bio');
      expect(updated.location?.city, 'Abuja');
    });

    test('clearLocation sends profile_location null', () async {
      adapter.onPatch('/api/v1/me', (options) {
        final body = options.data as Map<String, dynamic>;
        expect(body['profile_location'], isNull);

        return ResponseBody.fromString(
          jsonEncode(<String, dynamic>{
            'id': 'acc-kiki',
            'username': 'kiki',
            'display_name': 'Kiki',
            'email': 'kiki@example.com',
            'profile_location': null,
          }),
          200,
          headers: <String, List<String>>{
            Headers.contentTypeHeader: <String>[Headers.jsonContentType],
          },
        );
      });

      final updated = await repository.updateMe(clearLocation: true);
      expect(updated.location, isNull);
    });
  });

  group('settings and prefs', () {
    test('setMeasurementTemplate patches template wire name', () async {
      adapter.onPatch('/api/v1/me', (options) {
        final body = options.data as Map<String, dynamic>;
        expect(body['measurement_template'], 'men');

        return ResponseBody.fromString(
          jsonEncode(<String, dynamic>{
            'id': 'acc-kiki',
            'username': 'kiki',
            'display_name': 'Kiki',
            'email': 'kiki@example.com',
            'measurement_template': 'men',
          }),
          200,
          headers: <String, List<String>>{
            Headers.contentTypeHeader: <String>[Headers.jsonContentType],
          },
        );
      });

      final updated = await repository.setMeasurementTemplate(
        MeasurementTemplate.men,
      );
      expect(updated.measurementTemplate, MeasurementTemplate.men);
    });

    test('setNotificationPrefs patches notification toggles', () async {
      adapter.onPatch('/api/v1/me', (options) {
        final body = options.data as Map<String, dynamic>;
        final prefs = body['notification_prefs'] as Map<String, dynamic>;
        expect(prefs['quotes'], isFalse);
        expect(prefs['order_status'], isFalse);

        return ResponseBody.fromString(
          jsonEncode(<String, dynamic>{
            'id': 'acc-kiki',
            'username': 'kiki',
            'display_name': 'Kiki',
            'email': 'kiki@example.com',
            'notification_prefs': prefs,
          }),
          200,
          headers: <String, List<String>>{
            Headers.contentTypeHeader: <String>[Headers.jsonContentType],
          },
        );
      });

      final updated = await repository.setNotificationPrefs(
        const NotificationPrefs(quotesOrderStatus: false),
      );
      expect(updated.notificationPrefs.quotesOrderStatus, isFalse);
    });

    test('setPrivacyPrefs patches privacy settings', () async {
      adapter.onPatch('/api/v1/me', (options) {
        final body = options.data as Map<String, dynamic>;
        final privacy = body['privacy_prefs'] as Map<String, dynamic>;
        expect(privacy['ai_processing'], isFalse);
        expect(privacy['nearby_recommendations'], isFalse);

        return ResponseBody.fromString(
          jsonEncode(<String, dynamic>{
            'id': 'acc-kiki',
            'username': 'kiki',
            'display_name': 'Kiki',
            'email': 'kiki@example.com',
            'privacy_prefs': privacy,
          }),
          200,
          headers: <String, List<String>>{
            Headers.contentTypeHeader: <String>[Headers.jsonContentType],
          },
        );
      });

      final updated = await repository.setPrivacyPrefs(
        const PrivacyPrefs(
          aiProcessing: false,
          nearbyRecommendations: false,
        ),
      );
      expect(updated.privacyPrefs.aiProcessing, isFalse);
      expect(updated.privacyPrefs.nearbyRecommendations, isFalse);
    });
  });

  group('export and deletion', () {
    test('exportData returns account export payload', () async {
      adapter.onGet('/api/v1/me/export', (options) {
        return ResponseBody.fromString(
          jsonEncode(<String, dynamic>{
            'account': <String, dynamic>{'id': 'acc-kiki', 'username': 'kiki'},
            'sessions': <dynamic>[],
            'orders': <dynamic>[],
            'consent': <dynamic>[],
            'exported_at': '2026-07-22T12:00:00Z',
          }),
          200,
          headers: <String, List<String>>{
            Headers.contentTypeHeader: <String>[Headers.jsonContentType],
          },
        );
      });

      final export = await repository.exportData();
      expect(export['account'], isNotNull);
      expect(export['exported_at'], '2026-07-22T12:00:00Z');
    });

    test('requestDeletion sets deletionPending to true', () async {
      adapter.onPost('/api/v1/me/deletion', (options) {
        return ResponseBody.fromString(
          jsonEncode(<String, dynamic>{
            'id': 'acc-kiki',
            'username': 'kiki',
            'display_name': 'Kiki',
            'email': 'kiki@example.com',
            'deletion_state': 'deletion_pending',
          }),
          200,
          headers: <String, List<String>>{
            Headers.contentTypeHeader: <String>[Headers.jsonContentType],
          },
        );
      });

      final profile = await repository.requestDeletion();
      expect(profile.deletionPending, isTrue);
    });
  });

  group('consent endpoints', () {
    test('consent() fetches consent ledger', () async {
      adapter.onGet('/api/v1/consent', (options) {
        return ResponseBody.fromString(
          jsonEncode(<dynamic>[
            <String, dynamic>{
              'document': 'tos',
              'version': '2026-07',
              'accepted_at': '2026-07-22T10:00:00Z',
            },
          ]),
          200,
          headers: <String, List<String>>{
            Headers.contentTypeHeader: <String>[Headers.jsonContentType],
          },
        );
      });

      final records = await repository.consent();
      expect(records, hasLength(1));
      expect(records.first.document, 'tos');
      expect(records.first.version, '2026-07');
    });

    test('recordConsent() records acceptance', () async {
      adapter.onPost('/api/v1/consent', (options) {
        final body = options.data as Map<String, dynamic>;
        expect(body['document'], 'privacy');
        expect(body['version'], '2026-07');

        return ResponseBody.fromString(
          jsonEncode(<String, dynamic>{
            'document': 'privacy',
            'version': '2026-07',
            'accepted_at': '2026-07-22T12:00:00Z',
          }),
          201,
          headers: <String, List<String>>{
            Headers.contentTypeHeader: <String>[Headers.jsonContentType],
          },
        );
      });

      final record = await repository.recordConsent(
        document: 'privacy',
        version: '2026-07',
      );
      expect(record.document, 'privacy');
      expect(record.version, '2026-07');
    });
  });
}

class _MockAdapter implements HttpClientAdapter {
  final Map<String, ResponseBody Function(RequestOptions options)> _handlers =
      <String, ResponseBody Function(RequestOptions options)>{};

  void onGet(
    String path,
    ResponseBody Function(RequestOptions options) handler,
  ) {
    _handlers['GET $path'] = handler;
  }

  void onPost(
    String path,
    ResponseBody Function(RequestOptions options) handler,
  ) {
    _handlers['POST $path'] = handler;
  }

  void onPatch(
    String path,
    ResponseBody Function(RequestOptions options) handler,
  ) {
    _handlers['PATCH $path'] = handler;
  }

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final key = '${options.method} ${options.path}';
    final handler = _handlers[key];
    if (handler != null) {
      return handler(options);
    }

    return ResponseBody.fromString(
      jsonEncode(<String, dynamic>{
        'error': <String, dynamic>{
          'code': 'not_found',
          'message': 'No mock for $key',
        },
      }),
      404,
      headers: <String, List<String>>{
        Headers.contentTypeHeader: <String>[Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}
