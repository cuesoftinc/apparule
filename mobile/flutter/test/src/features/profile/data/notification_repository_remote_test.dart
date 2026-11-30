import 'dart:convert';
import 'dart:typed_data';

import 'package:apparule/src/features/profile/data/notification_repository_remote.dart';
import 'package:apparule/src/features/profile/domain/app_notification.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Dio dio;
  late _MockAdapter adapter;
  late NotificationRepositoryRemote repository;
  final fixedNow = DateTime.utc(2026, 7, 22, 12, 0);

  setUp(() {
    dio = Dio(BaseOptions(baseUrl: 'https://api.test'));
    adapter = _MockAdapter();
    dio.httpClientAdapter = adapter;
    repository = NotificationRepositoryRemote(
      dio: dio,
      now: () => fixedNow,
    );
  });

  group('notifications()', () {
    test('fetches and parses notifications newest first', () async {
      adapter.onGet('/api/v1/notifications', (options) {
        return ResponseBody.fromString(
          jsonEncode(<String, dynamic>{
            'items': <dynamic>[
              <String, dynamic>{
                'id': 'notif-1',
                'account_id': 'acc-kiki',
                'kind': 'comment',
                'payload_ref': 'post-10',
                'text': 'Great design!',
                'actor': <String, dynamic>{
                  'username': 'tunde',
                  'avatar_url': 'https://img.test/tunde.jpg',
                },
                'thumb_url': 'https://img.test/thumb1.jpg',
                'read_at': null,
                'created_at': '2026-07-22T10:00:00Z',
              },
              <String, dynamic>{
                'id': 'notif-2',
                'account_id': 'acc-kiki',
                'kind': 'quote',
                'payload_ref': 'req-20',
                'text': 'New quote received',
                'actor': <String, dynamic>{
                  'username': 'amara',
                  'avatar_url': null,
                },
                'thumb_url': null,
                'read_at': '2026-07-22T11:00:00Z',
                'created_at': '2026-07-22T11:00:00Z',
              },
            ],
          }),
          200,
          headers: <String, List<String>>{
            Headers.contentTypeHeader: <String>[Headers.jsonContentType],
          },
        );
      });

      final list = await repository.notifications();
      expect(list, hasLength(2));
      // notif-2 is newer than notif-1
      expect(list.first.id, 'notif-2');
      expect(list.first.kind, NotificationKind.quote);
      expect(list.first.kind.isOrderKind, isTrue);
      expect(list.first.unread, isFalse);

      expect(list.last.id, 'notif-1');
      expect(list.last.kind, NotificationKind.comment);
      expect(list.last.kind.isOrderKind, isFalse);
      expect(list.last.unread, isTrue);
      expect(list.last.actorUsername, 'tunde');
      expect(list.last.actorAvatarUrl, 'https://img.test/tunde.jpg');
      expect(list.last.thumbUrl, 'https://img.test/thumb1.jpg');
    });

    test('filters out dismissed notification IDs', () async {
      adapter.onGet('/api/v1/notifications', (options) {
        return ResponseBody.fromString(
          jsonEncode(<String, dynamic>{
            'items': <dynamic>[
              <String, dynamic>{
                'id': 'notif-1',
                'kind': 'comment',
                'payload_ref': 'post-1',
                'text': 'A comment',
                'created_at': '2026-07-22T10:00:00Z',
              },
              <String, dynamic>{
                'id': 'notif-2',
                'kind': 'like',
                'payload_ref': 'post-2',
                'text': 'A like',
                'created_at': '2026-07-22T11:00:00Z',
              },
            ],
          }),
          200,
          headers: <String, List<String>>{
            Headers.contentTypeHeader: <String>[Headers.jsonContentType],
          },
        );
      });

      adapter.onDelete('/api/v1/notifications/notif-1', (options) {
        return ResponseBody.fromString(
          '',
          204,
          headers: <String, List<String>>{
            Headers.contentTypeHeader: <String>[Headers.jsonContentType],
          },
        );
      });

      await repository.remove('notif-1');
      final list = await repository.notifications();
      expect(list, hasLength(1));
      expect(list.first.id, 'notif-2');
    });
  });

  group('markAllRead()', () {
    test('posts to read endpoint and clears unread status', () async {
      var postCalled = false;
      adapter.onGet('/api/v1/notifications', (options) {
        return ResponseBody.fromString(
          jsonEncode(<String, dynamic>{
            'items': <dynamic>[
              <String, dynamic>{
                'id': 'notif-1',
                'kind': 'quote',
                'payload_ref': 'req-1',
                'text': 'Quote',
                'read_at': null,
                'created_at': '2026-07-22T10:00:00Z',
              },
            ],
          }),
          200,
          headers: <String, List<String>>{
            Headers.contentTypeHeader: <String>[Headers.jsonContentType],
          },
        );
      });

      adapter.onPost('/api/v1/notifications/read', (options) {
        postCalled = true;
        return ResponseBody.fromString(
          '',
          204,
          headers: <String, List<String>>{
            Headers.contentTypeHeader: <String>[Headers.jsonContentType],
          },
        );
      });

      await repository.notifications();
      expect(await repository.unreadOrderCount(), 1);

      await repository.markAllRead();
      expect(postCalled, isTrue);
      expect(await repository.unreadOrderCount(), 0);
    });
  });

  group('markOrderKindsRead()', () {
    test('marks only unread order-kind notifications', () async {
      List<String>? markedIds;
      adapter.onGet('/api/v1/notifications', (options) {
        return ResponseBody.fromString(
          jsonEncode(<String, dynamic>{
            'items': <dynamic>[
              <String, dynamic>{
                'id': 'notif-order',
                'kind': 'quote',
                'payload_ref': 'req-1',
                'text': 'Quote',
                'read_at': null,
                'created_at': '2026-07-22T10:00:00Z',
              },
              <String, dynamic>{
                'id': 'notif-social',
                'kind': 'comment',
                'payload_ref': 'post-1',
                'text': 'Nice post',
                'read_at': null,
                'created_at': '2026-07-22T10:05:00Z',
              },
            ],
          }),
          200,
          headers: <String, List<String>>{
            Headers.contentTypeHeader: <String>[Headers.jsonContentType],
          },
        );
      });

      adapter.onPost('/api/v1/notifications/read', (options) {
        final body = options.data as Map<String, dynamic>;
        markedIds = (body['ids'] as List<dynamic>).cast<String>();
        return ResponseBody.fromString(
          '',
          204,
          headers: <String, List<String>>{
            Headers.contentTypeHeader: <String>[Headers.jsonContentType],
          },
        );
      });

      await repository.notifications();
      await repository.markOrderKindsRead();

      expect(markedIds, <String>['notif-order']);
      expect(await repository.unreadOrderCount(), 0);
    });
  });

  group('remove() and unreadOrderCount()', () {
    test('remove deletes notification and updates unread count', () async {
      adapter.onGet('/api/v1/notifications', (options) {
        return ResponseBody.fromString(
          jsonEncode(<String, dynamic>{
            'items': <dynamic>[
              <String, dynamic>{
                'id': 'notif-1',
                'kind': 'quote',
                'payload_ref': 'req-1',
                'text': 'Quote',
                'read_at': null,
                'created_at': '2026-07-22T10:00:00Z',
              },
            ],
          }),
          200,
          headers: <String, List<String>>{
            Headers.contentTypeHeader: <String>[Headers.jsonContentType],
          },
        );
      });

      adapter.onDelete('/api/v1/notifications/notif-1', (options) {
        return ResponseBody.fromString(
          '',
          204,
          headers: <String, List<String>>{
            Headers.contentTypeHeader: <String>[Headers.jsonContentType],
          },
        );
      });

      expect(await repository.unreadOrderCount(), 1);
      await repository.remove('notif-1');
      expect(await repository.unreadOrderCount(), 0);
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

  void onDelete(
    String path,
    ResponseBody Function(RequestOptions options) handler,
  ) {
    _handlers['DELETE $path'] = handler;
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
