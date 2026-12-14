import 'dart:convert';

import 'package:apparule/src/features/profile/data/notification_repository_api.dart';
import 'package:apparule/src/features/profile/domain/app_notification.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../../helpers/recording_dio.dart';

Map<String, Object?> _note(
  String id,
  String kind, {
  String? readAt,
  Map<String, Object?>? actor,
}) => <String, Object?>{
  'id': id,
  'kind': kind,
  'payload_ref': 'ref-$id',
  'text': 'text $id',
  'actor': actor,
  'thumb_url': null,
  'read_at': readAt,
  'created_at': '2026-07-22T10:00:00Z',
};

void main() {
  RecordingDio rig() => RecordingDio((options, body) {
    if (options.method == 'POST') return jsonReply(204, <String, Object?>{});
    if (options.queryParameters['cursor'] == 'next') {
      return jsonReply(200, <String, Object?>{
        'items': <Object?>[_note('n3', 'like')],
        'next_cursor': null,
      });
    }
    return jsonReply(200, <String, Object?>{
      'items': <Object?>[
        _note(
          'n1',
          'follow',
          actor: <String, Object?>{
            'username': 'iyabo.asooke',
            'avatar_url': null,
          },
        ),
        _note('n2', 'quote'),
        _note('n9', 'deletion_cancelled'),
      ],
      'next_cursor': 'next',
    });
  });

  test(
    'reads a page at a time and skips kinds the app has no row for',
    () async {
      final server = rig();
      final repository = NotificationRepositoryApi(dio: server.dio);
      final first = await repository.notificationsPage();
      expect(server.requests.last.options.queryParameters['limit'], 20);
      expect(first.nextCursor, 'next');
      final second = await repository.notificationsPage(
        cursor: first.nextCursor,
      );
      expect(server.requests.last.options.queryParameters['cursor'], 'next');
      expect(second.nextCursor, isNull);
      final list = <AppNotification>[...first.items, ...second.items];

      expect(list.map((note) => note.id), <String>['n1', 'n2', 'n3']);
      expect(list.first.actorUsername, 'iyabo.asooke');
      expect(list[1].actorUsername, 'Apparule');
      expect(list.first.kind, NotificationKind.follow);
      expect(list.first.unread, isTrue);
    },
  );

  test(
    'mark all read posts an empty body; order kinds post their ids',
    () async {
      final server = rig();
      final repository = NotificationRepositoryApi(dio: server.dio);

      await repository.markAllRead();
      await repository.markOrderKindsRead();

      final posts = server.requests
          .where((request) => request.options.method == 'POST')
          .toList();
      expect(posts[0].options.path, '/api/v1/notifications/read');
      expect(jsonDecode(posts[0].body), <String, Object?>{});
      expect(jsonDecode(posts[1].body), <String, Object?>{
        'ids': <String>['n2'],
      });
      expect(
        (await repository.unread()).where((n) => n.kind.isOrderKind).length,
        1,
      );
    },
  );

  test('the parent approval notices keep their rows', () async {
    final server = RecordingDio(
      (options, body) => jsonReply(200, <String, Object?>{
        'items': <Object?>[
          _note('p1', 'parent_consent_approved'),
          _note('p2', 'parent_consent_declined'),
          _note('p3', 'parent_consent_expired'),
        ],
        'next_cursor': null,
      }),
    );
    final list = (await NotificationRepositoryApi(
      dio: server.dio,
    ).notificationsPage()).items;

    expect(list.map((note) => note.kind), <NotificationKind>[
      NotificationKind.parentConsentApproved,
      NotificationKind.parentConsentDeclined,
      NotificationKind.parentConsentExpired,
    ]);
    expect(list.every((note) => note.kind.isParentConsentKind), isTrue);
    expect(list.every((note) => note.actorUsername == 'Apparule'), isTrue);
  });

  test('clearing a row deletes it at the API, so it stays gone', () async {
    final server = RecordingDio((options, body) {
      if (options.method == 'DELETE') {
        return jsonReply(204, <String, Object?>{});
      }
      return jsonReply(200, <String, Object?>{
        'items': <Object?>[_note('n2', 'quote')],
        'next_cursor': null,
      });
    });
    final repository = NotificationRepositoryApi(dio: server.dio);

    await repository.remove('n1');

    final deletes = server.requests
        .where((request) => request.options.method == 'DELETE')
        .toList();
    expect(deletes.single.options.path, '/api/v1/notifications/n1');
    expect(
      (await repository.notificationsPage()).items.map((note) => note.id),
      <String>['n2'],
    );
  });

  test('a delete the server refuses is thrown, not hidden', () async {
    final server = RecordingDio(
      (options, body) => jsonReply(403, <String, Object?>{
        'error': <String, Object?>{'code': 'forbidden'},
      }),
    );

    await expectLater(
      NotificationRepositoryApi(dio: server.dio).remove('n1'),
      throwsA(isA<DioException>()),
    );
  });

  test("a reporter's report_update reads as a row from Apparule", () async {
    final server = RecordingDio(
      (options, body) => jsonReply(200, <String, Object?>{
        'items': <Object?>[_note('n4', 'report_update')],
        'next_cursor': null,
      }),
    );
    final list = (await NotificationRepositoryApi(
      dio: server.dio,
    ).notificationsPage()).items;

    expect(list.single.kind, NotificationKind.reportUpdate);
    expect(list.single.actorUsername, 'Apparule');
    expect(list.single.kind.isOrderKind, isFalse);
  });
}
