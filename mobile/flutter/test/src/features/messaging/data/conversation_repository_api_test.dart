import 'package:apparule/src/core/data/api_errors.dart';
import 'package:apparule/src/core/data/api_viewer.dart';
import 'package:apparule/src/core/data/not_found.dart';
import 'package:apparule/src/features/messaging/data/conversation_json.dart';
import 'package:apparule/src/features/messaging/data/conversation_repository_api.dart';
import 'package:apparule/src/features/messaging/domain/conversation.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../../helpers/recording_dio.dart';

Map<String, Object?> _account(String username, {String? avatar}) => {
  'id': 'id-$username',
  'username': username,
  'display_name': '${username[0].toUpperCase()}${username.substring(1)} Person',
  'avatar_url': avatar ?? 'https://cdn.example.com/$username.jpg',
  'is_designer': username == 'obi',
  'verified': false,
};

Map<String, Object?> _message(
  String id,
  String sender,
  String body, {
  String kind = 'text',
  bool deleted = false,
  String at = '2026-12-05T10:00:00Z',
  Map<String, Object?>? shared,
  String? myReaction,
}) => {
  'id': id,
  'conversation_id': 'c1',
  'sender': _account(sender),
  'kind': kind,
  'body': body,
  'created_at': at,
  'deleted': deleted,
  'shared_ref': ?shared,
  'my_reaction': ?myReaction,
};

// The reaction the fake API holds for the viewer on message m3.
String? _savedReaction;

ResponseBody _handle(RequestOptions o, String body) {
  final path = o.path;
  if (path == '/api/v1/conversations/c1/messages/m-missing/reaction') {
    return jsonReply(404, {
      'error': {
        'code': 'not_found',
        'message': 'gone',
        'details': <String, Object?>{},
      },
    });
  }
  if (path == '/api/v1/conversations/c1/messages/m3/reaction') {
    _savedReaction = o.method == 'PUT'
        ? RegExp('"emoji":"([^"]+)"').firstMatch(body)?.group(1)
        : null;
    return ResponseBody.fromString('', 204);
  }
  if (path == '/api/v1/me') {
    return jsonReply(200, {'id': 'id-viewer', 'username': 'viewer'});
  }
  if (path == '/api/v1/inbox') {
    final requests = o.queryParameters['folder'] == 'requests';
    return jsonReply(200, {
      'items': requests
          ? [
              {
                'kind': 'direct',
                'id': 'c-req',
                'title': 'Akosua',
                'avatar_url': 'https://cdn.example.com/akosua.jpg',
                'participants': [_account('akosua')],
                'last_message': {
                  'preview': 'Hi, I loved your work',
                  'at': '2026-12-05T08:00:00Z',
                  'sender_id': 'id-akosua',
                },
                'unread': 1,
                'muted': false,
              },
            ]
          : [
              {
                'kind': 'direct',
                'id': 'c1',
                'title': 'Obi',
                'avatar_url': 'https://cdn.example.com/obi.jpg',
                'participants': [_account('obi')],
                'last_message': {
                  'preview': 'Lunch after?',
                  'at': '2026-12-05T10:00:00Z',
                  'sender_id': 'id-obi',
                },
                'unread': 2,
                'muted': false,
              },
              {
                'kind': 'group',
                'id': 'g1',
                'title': 'Aso-ebi crew',
                'avatar_url': null,
                'participants': [_account('obi'), _account('noor')],
                'last_message': {
                  'preview': 'Colours chosen',
                  'at': '2026-12-05T11:00:00Z',
                  'sender_id': 'id-noor',
                },
                'unread': 0,
                'muted': false,
              },
              {
                'kind': 'order',
                'id': 'req-1',
                'title': 'Maison',
                'participants': [_account('maison')],
                'last_message': {
                  'preview': 'Quote sent',
                  'at': '2026-12-05T09:00:00Z',
                },
                'unread': 0,
                'muted': false,
                'order': {
                  'request_id': 'req-1',
                  'order_number': 'APR-1',
                  'thumb_url': 'https://cdn.example.com/look.jpg',
                  'status': 'quoted',
                  'status_label': 'Quote sent',
                  'price': {'amount_minor': 8500, 'currency': 'GBP'},
                },
              },
            ],
      'next_cursor': null,
    });
  }
  if (path == '/api/v1/inbox/unread') {
    return jsonReply(200, {'primary': 5, 'requests': 1});
  }
  if (path == '/api/v1/conversations/c1' && o.method == 'GET') {
    return jsonReply(200, {
      'id': 'c1',
      'kind': 'direct',
      'title': null,
      'members': [
        {'account': _account('obi'), 'role': 'member', 'state': 'active'},
        {'account': _account('viewer'), 'role': 'member', 'state': 'active'},
      ],
      'locked': false,
      'created_at': '2026-12-04T10:00:00Z',
    });
  }
  if (path == '/api/v1/conversations/c1/messages' && o.method == 'GET') {
    if (o.queryParameters['before'] == 'm1') {
      return jsonReply(200, {
        'items': [
          _message(
            'm0',
            'obi',
            'gone',
            deleted: true,
            at: '2026-12-05T07:00:00Z',
          ),
        ],
        'next_cursor': null,
      });
    }
    return jsonReply(200, {
      'items': [
        _message('m3', 'obi', 'Lunch after?', myReaction: _savedReaction),
        _message(
          'm2',
          'obi',
          '',
          kind: 'shared_post',
          at: '2026-12-05T09:00:00Z',
          shared: {'type': 'post', 'id': 'post-5'},
        ),
        _message('m1', 'viewer', 'Saturday works', at: '2026-12-05T08:00:00Z'),
      ],
      'next_cursor': 'm1',
    });
  }
  if (path == '/api/v1/conversations/c1/read') {
    return ResponseBody.fromString('', 204);
  }
  if (path == '/api/v1/conversations/c1/messages' && o.method == 'POST') {
    if (body.contains('boom')) {
      return jsonReply(409, {
        'error': {
          'code': 'messaging_unavailable',
          'message': 'no',
          'details': <String, Object?>{},
        },
      });
    }
    return jsonReply(201, _message('m4', 'viewer', 'Sent text'));
  }
  if (path == '/api/v1/conversations/c1/messages/m1') {
    return ResponseBody.fromString('', 204);
  }
  if (path == '/api/v1/conversations/c-req/accept' ||
      path == '/api/v1/conversations/c-req/decline') {
    return ResponseBody.fromString('', 204);
  }
  if (path == '/api/v1/inbox/recipients') {
    return jsonReply(200, {
      'items': [
        {'account': _account('noor'), 'follows_you': true, 'you_follow': true},
      ],
      'next_cursor': null,
    });
  }
  if (path == '/api/v1/conversations' && o.method == 'POST') {
    return jsonReply(201, {
      'id': 'c-new',
      'kind': 'direct',
      'title': null,
      'members': [
        {'account': _account('noor'), 'role': 'member', 'state': 'active'},
        {'account': _account('viewer'), 'role': 'owner', 'state': 'active'},
      ],
      'locked': false,
      'created_at': '2026-12-05T12:00:00Z',
    });
  }
  if (path == '/api/v1/requests/req-1/messages') {
    if (o.method == 'POST') {
      return jsonReply(201, {
        'id': 'om2',
        'request_id': 'req-1',
        'author_id': 'id-viewer',
        'body': 'Thanks',
        'created_at': '2026-12-05T13:00:00Z',
      });
    }
    return jsonReply(200, {
      'items': [
        {
          'id': 'om3',
          'request_id': 'req-1',
          'author_id': 'id-viewer',
          'body': '',
          'image_url': 'https://cdn.example.com/a.jpg',
          'attachments': [
            {'id': 'a1', 'url': 'https://cdn.example.com/a.jpg'},
            {'id': 'a2', 'url': 'https://cdn.example.com/b.jpg'},
          ],
          'reply_to_id': 'om1',
          'reply_to': {
            'id': 'om1',
            'kind': 'text',
            'preview': 'Here is the quote',
            'deleted': false,
            'sender': _account('maison'),
          },
          'created_at': '2026-12-05T09:30:00Z',
        },
        {
          'id': 'om1',
          'request_id': 'req-1',
          'author_id': 'id-maison',
          'body': 'Here is the quote',
          'created_at': '2026-12-05T09:00:00Z',
        },
      ],
      'next_cursor': null,
    });
  }
  return jsonReply(500, {'unexpected': '${o.method} $path'});
}

void main() {
  late RecordingDio rig;
  late ConversationRepositoryApi repo;

  setUp(() {
    _savedReaction = null;
    rig = RecordingDio(_handle);
    repo = ConversationRepositoryApi(dio: rig.dio, viewer: ApiViewer(rig.dio));
  });

  test(
    'the inbox lists direct, group and order rows as the API pages them',
    () async {
      final page = await repo.inboxPage();
      final inbox = page.items;
      expect(page.nextCursor, isNull);
      expect(rig.requests.last.options.queryParameters['limit'], 20);
      expect(inbox.map((c) => c.id), <String>['c1', 'g1', 'req-1']);
      final direct = inbox.firstWhere((c) => c.id == 'c1');
      expect(direct.kind, ConversationKind.direct);
      expect(direct.unread, isTrue);
      expect(direct.lastLine, 'Lunch after?');
      expect(direct.avatarAssets, <String>['https://cdn.example.com/obi.jpg']);
      final group = inbox.firstWhere((c) => c.id == 'g1');
      expect(group.kind, ConversationKind.group);
      expect(group.lastAuthor, 'Noor');
      expect(group.avatarAssets, hasLength(2));
      final order = inbox.firstWhere((c) => c.id == 'req-1');
      expect(order.kind, ConversationKind.order);
      expect(order.orderId, 'req-1');
      expect(order.orderLine, 'Quote sent · £85');
      expect(order.avatarAssets, <String>['https://cdn.example.com/look.jpg']);
    },
  );

  test('the Requests folder rows are requests', () async {
    final requests = (await repo.requestsPage()).items;
    expect(requests.single.kind, ConversationKind.request);
    expect(rig.requests.single.options.queryParameters['folder'], 'requests');
  });

  test(
    'a thread opens on its newest page and pages older with before',
    () async {
      final thread = await repo.thread('c1');
      expect(thread.members, <String>['obi']);
      expect(thread.canSend, isTrue);

      final first = await repo.messagesPage('c1');
      expect(first.items.map((m) => m.id), <String>['m3', 'm2', 'm1']);
      expect(first.nextCursor, 'm1');
      expect(first.items[0].mine, isFalse);
      expect(first.items[1].kind, MessageKind.sharedLook);
      expect(first.items[1].refId, 'post-5');
      expect(first.items[2].mine, isTrue);
      final read = rig.requests.firstWhere(
        (r) => r.options.path == '/api/v1/conversations/c1/read',
      );
      expect(read.body, contains('"message_id":"m3"'));

      final older = await repo.messagesPage('c1', cursor: first.nextCursor);
      expect(older.items.map((m) => m.id), <String>['m0']);
      expect(older.items.single.kind, MessageKind.deleted);
      expect(older.nextCursor, isNull);
      final asked = rig.requests
          .where((r) => r.options.path == '/api/v1/conversations/c1/messages')
          .toList();
      expect(asked.first.options.queryParameters['limit'], 20);
      expect(
        asked.first.options.queryParameters.containsKey('before'),
        isFalse,
      );
      expect(asked.last.options.queryParameters['before'], 'm1');
      expect(
        rig.requests
            .where((r) => r.options.path == '/api/v1/conversations/c1/read')
            .length,
        1,
        reason: 'an older page does not move the read marker',
      );
    },
  );

  test('sending posts a text message and returns the stored one', () async {
    final message = await repo.send('c1', 'Sent text');
    expect(message.id, 'm4');
    expect(message.mine, isTrue);
    expect(message.state, MessageState.sent);
    final sent = rig.requests.last;
    expect(sent.body, contains('"kind":"text"'));
    expect(sent.body, contains('"body":"Sent text"'));
  });

  test(
    'a reply names the message it answers and reads back its quote',
    () async {
      await repo.send('c1', 'Sent text', replyToId: 'm3');
      expect(rig.requests.last.body, contains('"reply_to_id":"m3"'));

      final photo = messageFromJson(<String, dynamic>{
        ..._message('m5', 'obi', 'the fabric', kind: 'image'),
        'attachments': <Object?>[
          <String, Object?>{'id': 'a1', 'url': 'https://cdn.example.com/1.jpg'},
          <String, Object?>{'id': 'a2', 'url': 'https://cdn.example.com/2.jpg'},
        ],
        'reply_to': <String, Object?>{
          'id': 'm3',
          'kind': 'text',
          'preview': 'Lunch after?',
          'deleted': false,
          'sender': _account('viewer'),
        },
      }, viewerId: 'id-viewer');
      expect(photo.kind, MessageKind.photo);
      expect(photo.photos, <String>[
        'https://cdn.example.com/1.jpg',
        'https://cdn.example.com/2.jpg',
      ]);
      expect(photo.text, 'the fabric');
      expect(photo.quote?.id, 'm3');
      expect(photo.quote?.preview, 'Lunch after?');
      expect(photo.quote?.author, 'Viewer Person');
    },
  );

  test('a messaging refusal is thrown, not hidden as a failed row', () async {
    await expectLater(repo.send('c1', 'boom'), throwsA(isA<ApiFailure>()));
  });

  test(
    'a dropped connection leaves a failed row that retry re-sends',
    () async {
      var offline = true;
      final flaky = RecordingDio((o, body) {
        if (offline && o.method == 'POST') {
          throw DioException.connectionError(requestOptions: o, reason: 'off');
        }
        return _handle(o, body);
      });
      final flakyRepo = ConversationRepositoryApi(
        dio: flaky.dio,
        viewer: ApiViewer(flaky.dio),
      );
      final failed = await flakyRepo.send('c1', 'Sent text');
      expect(failed.state, MessageState.failed);
      offline = false;
      final retried = await flakyRepo.retry('c1', failed.id);
      expect(retried.state, MessageState.sent);
      expect(retried.id, 'm4');
    },
  );

  test('delete for everyone calls the message route', () async {
    await repo.deleteMessage('c1', 'm1');
    expect(rig.requests.last.options.method, 'DELETE');
    expect(
      rig.requests.last.options.path,
      '/api/v1/conversations/c1/messages/m1',
    );
  });

  test(
    'a reaction is saved on the API and read back with the thread',
    () async {
      await repo.react('c1', 'm3', '❤️');
      expect(rig.requests.last.options.method, 'PUT');
      expect(
        rig.requests.last.options.path,
        '/api/v1/conversations/c1/messages/m3/reaction',
      );
      expect(rig.requests.last.body, contains('❤️'));
      expect((await repo.messagesPage('c1')).items.first.reaction, '❤️');

      // Another reaction replaces it; the same one again takes it back.
      await repo.react('c1', 'm3', '🔥');
      expect(rig.requests.last.options.method, 'PUT');
      expect((await repo.messagesPage('c1')).items.first.reaction, '🔥');
      await repo.react('c1', 'm3', '🔥');
      expect(rig.requests.last.options.method, 'DELETE');
      expect((await repo.messagesPage('c1')).items.first.reaction, isNull);
    },
  );

  test('a reaction the API refuses is not kept', () async {
    await expectLater(
      repo.react('c1', 'm-missing', '❤️'),
      throwsA(isA<NotFoundError>()),
    );
  });

  test('accept and decline call their routes', () async {
    await repo.accept('c-req');
    await repo.decline('c-req');
    expect(rig.requests.map((r) => r.options.path), <String>[
      '/api/v1/conversations/c-req/accept',
      '/api/v1/conversations/c-req/decline',
    ]);
  });

  test('people come from the recipients route', () async {
    final people = await repo.people('noo');
    expect(people.single.username, 'noor');
    expect(rig.requests.single.options.queryParameters['q'], 'noo');
  });

  test('create resolves usernames to account ids first', () async {
    await repo.people('noor');
    final created = await repo.create(<String>['noor']);
    expect(created.id, 'c-new');
    final post = rig.requests.firstWhere(
      (r) =>
          r.options.method == 'POST' &&
          r.options.path == '/api/v1/conversations',
    );
    expect(post.body, contains('"members":["id-noor"]'));
  });

  test('the unread badge reads the primary count', () async {
    expect(await repo.unreadCount(), 5);
  });

  test('an order row opens the request thread and sends there', () async {
    await repo.inboxPage();
    final thread = await repo.thread('req-1');
    expect(thread.summary.kind, ConversationKind.order);
    final messages = (await repo.messagesPage('req-1')).items;
    expect(messages.last.text, 'Here is the quote');
    expect(messages.last.mine, isFalse);
    final sent = await repo.send('req-1', 'Thanks');
    expect(sent.mine, isTrue);
    expect(rig.requests.last.options.path, '/api/v1/requests/req-1/messages');
  });

  test('an order thread reads photos and the quote of a reply', () async {
    await repo.inboxPage();
    final photos = (await repo.messagesPage('req-1')).items.first;
    expect(photos.kind, MessageKind.photo);
    expect(photos.photos, <String>[
      'https://cdn.example.com/a.jpg',
      'https://cdn.example.com/b.jpg',
    ]);
    expect(photos.text, isNull);
    expect(photos.quote?.preview, 'Here is the quote');
    expect(photos.quote?.author, 'Maison Person');
  });

  test('a reply in an order thread names the message it answers', () async {
    await repo.inboxPage();
    await repo.thread('req-1');
    await repo.send('req-1', 'Thanks', replyToId: 'om1');
    expect(rig.requests.last.options.path, '/api/v1/requests/req-1/messages');
    expect(rig.requests.last.body, contains('"reply_to_id":"om1"'));
  });

  test(
    'an order thread pages newest first with order=desc',
    () async {
      // order=desc lists a request's messages newest first by offset: 45
      // messages in pages of 20, 20 and 5.
      final server = RecordingDio((o, body) {
        if (o.path == '/api/v1/me') {
          return jsonReply(200, {'id': 'id-viewer', 'username': 'viewer'});
        }
        if (o.path == '/api/v1/conversations/req-9') {
          return jsonReply(404, {
            'error': {
              'code': 'not_found',
              'message': 'no',
              'details': <String, Object?>{},
            },
          });
        }
        expect(o.queryParameters['order'], 'desc');
        final start = int.tryParse('${o.queryParameters['cursor'] ?? 0}') ?? 0;
        final end = (start + 20).clamp(0, 45);
        return jsonReply(200, {
          'items': [
            for (var i = start; i < end; i++)
              {
                'id': 'om${44 - i}',
                'request_id': 'req-9',
                'author_id': 'id-maison',
                'body': 'order message ${44 - i}',
                'created_at': DateTime.utc(
                  2026,
                  12,
                  5,
                  10,
                  44 - i,
                ).toIso8601String(),
              },
          ],
          'next_cursor': end < 45 ? '$end' : null,
        });
      });
      final orders = ConversationRepositoryApi(
        dio: server.dio,
        viewer: ApiViewer(server.dio),
      );
      // A 404 on the conversation marks the id as an order thread.
      expect(
        (await orders.thread('req-9')).summary.kind,
        ConversationKind.order,
      );
      final first = await orders.messagesPage('req-9');
      expect(first.items.map((m) => m.id).first, 'om44');
      expect(first.items, hasLength(20));
      final second = await orders.messagesPage(
        'req-9',
        cursor: first.nextCursor,
      );
      final third = await orders.messagesPage(
        'req-9',
        cursor: second.nextCursor,
      );
      final ids = <String>[
        ...first.items.map((m) => m.id),
        ...second.items.map((m) => m.id),
        ...third.items.map((m) => m.id),
      ];
      expect(ids, <String>[for (var i = 44; i >= 0; i--) 'om$i']);
      expect(third.nextCursor, isNull);
    },
  );
}
