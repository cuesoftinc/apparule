import 'package:apparule/src/core/data/api_errors.dart';
import 'package:apparule/src/features/live_events/data/live_repository_api.dart';
import 'package:apparule/src/features/live_events/data/live_scale_repository.dart';
import 'package:apparule/src/features/live_events/domain/live_event.dart';
import 'package:apparule/src/features/live_events/domain/live_scale.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../../helpers/recording_dio.dart';

Map<String, Object?> _host() => <String, Object?>{
  'id': 'acc-1',
  'username': 'zainab',
  'display_name': 'Atelier Zainab',
  'avatar_url': null,
  'is_designer': true,
  'verified': false,
};

Map<String, Object?> _look(int n, {bool current = false, int? price = 8500}) =>
    <String, Object?>{
      'id': 'look-$n',
      'post_id': 'post-$n',
      'position': n - 1,
      'caption': 'Look $n',
      'designer': _host(),
      'cover_url': null,
      'price_minor': price,
      'currency': price == null ? null : 'GBP',
      'current': current,
      'orderable': price != null,
    };

void main() {
  group('LiveScaleRepositoryApi', () {
    test('reads the running order with the look on the runway', () async {
      final rig = RecordingDio(
        (o, _) => jsonReply(200, <String, Object?>{
          'items': <Object?>[_look(1), _look(2, current: true, price: null)],
        }),
      );
      final looks = await LiveScaleRepositoryApi(dio: rig.dio).looks('s1');
      expect(rig.requests.single.options.path, '/api/v1/live/s1/looks');
      expect(looks.map((l) => l.postId), <String>['post-1', 'post-2']);
      expect(looks[0].orderable, isTrue);
      expect(looks[1].current, isTrue);
      expect(looks[1].orderable, isFalse);
    });

    test('sets the running order and moderates the chat', () async {
      final rig = RecordingDio((o, _) {
        if (o.method == 'PUT') {
          return jsonReply(200, <String, Object?>{
            'items': <Object?>[_look(2), _look(1)],
          });
        }
        return jsonReply(204, <String, Object?>{});
      });
      final repo = LiveScaleRepositoryApi(dio: rig.dio);
      final order = await repo.setLooks('s1', <String>['post-2', 'post-1']);
      await repo.hideComment('s1', 'c9');
      await repo.muteViewer('s1', 'acc-3');
      expect(
        rig.requests.map((r) => '${r.options.method} ${r.options.path}'),
        <String>[
          'PUT /api/v1/live/s1/looks',
          'POST /api/v1/live/s1/comments/c9/hide',
          'POST /api/v1/live/s1/mutes',
        ],
      );
      expect(rig.requests[0].body, contains('"post_ids":["post-2","post-1"]'));
      expect(rig.requests[2].body, contains('"account_id":"acc-3"'));
      expect(order.map((l) => l.postId), <String>['post-2', 'post-1']);
    });

    test('shows a look, clips a window, posts and sets access', () async {
      final rig = RecordingDio((o, _) {
        if (o.path.endsWith('/highlights') && o.method == 'POST') {
          return jsonReply(202, <String, Object?>{
            'id': 'h1',
            'source': 'host',
            'start_s': 30,
            'end_s': 60,
            'caption': '',
            'status': 'requested',
          });
        }
        return jsonReply(204, <String, Object?>{});
      });
      final repo = LiveScaleRepositoryApi(dio: rig.dio);
      await repo.showLook('s1', 'look-2');
      final made = await repo.clip('s1', startS: 30, endS: 60);
      await repo.postHighlight('s1', 'h1');
      await repo.setAccess('s1', LiveAccess.ticketed);
      expect(
        rig.requests.map((r) => '${r.options.method} ${r.options.path}'),
        <String>[
          'POST /api/v1/live/s1/looks/look-2/show',
          'POST /api/v1/live/s1/highlights',
          'POST /api/v1/live/s1/highlights/h1/post',
          'PATCH /api/v1/live/s1/settings',
        ],
      );
      expect(rig.requests[1].body, contains('"start_s":30'));
      expect(rig.requests[3].body, contains('"access":"ticketed"'));
      expect(made.status, HighlightStatus.requested);
      expect(made.automatic, isFalse);
    });

    test('reads highlights, automatic ones named', () async {
      final rig = RecordingDio(
        (o, _) => jsonReply(200, <String, Object?>{
          'items': <Object?>[
            <String, Object?>{
              'id': 'h1',
              'source': 'auto',
              'start_s': 10,
              'end_s': 55,
              'status': 'posted',
            },
          ],
        }),
      );
      final list = await LiveScaleRepositoryApi(dio: rig.dio).highlights('s1');
      expect(list.single.automatic, isTrue);
      expect(list.single.status, HighlightStatus.posted);
    });

    test('a refusal arrives typed', () async {
      final rig = RecordingDio(
        (o, _) => jsonReply(404, <String, Object?>{
          'error': <String, Object?>{'code': 'not_found', 'message': 'x'},
        }),
      );
      await expectLater(
        LiveScaleRepositoryApi(dio: rig.dio).showLook('s1', 'nope'),
        throwsA(isA<StateError>()),
      );
    });
  });

  group('the room payload', () {
    test('a stream carries its access, load and current look', () {
      final json = <String, Object?>{
        'id': 's1',
        'host': _host(),
        'title': 'Opening Night',
        'status': 'live',
        'viewers': 30000,
        'access': 'ticketed',
        'current_look_id': 'look-2',
        'load': <String, Object?>{
          'level': 'heavy',
          'chat': 'followers',
          'poll_comments_ms': 8000,
          'slow_mode_s': 20,
        },
      };
      final rig = RecordingDio((o, _) => jsonReply(200, json));
      expect(rig.requests, isEmpty);
      final load = liveLoadFromJson(json['load']);
      expect(load.level, LiveLoadLevel.heavy);
      expect(load.chat, LiveChatMode.followers);
      expect(load.pollCommentsMs, 8000);
      expect(load.crowded, isTrue);
      expect(liveLoadFromJson(null).crowded, isFalse);
      expect(
        liveLoadFromJson(<String, Object?>{
          'level': 'overflow',
          'chat': 'closed',
        }).chat,
        LiveChatMode.closed,
      );
    });
  });

  group('LiveRepositoryApi.stream', () {
    test(
      'a ticketed show with no ticket names the event to buy from',
      () async {
        final rig = RecordingDio((o, _) {
          if (o.method == 'GET') {
            return jsonReply(200, <String, Object?>{
              'id': 's1',
              'host': _host(),
              'title': 'Opening Night',
              'status': 'live',
              'event_id': 'event-9',
              'access': 'ticketed',
            });
          }
          return jsonReply(403, <String, Object?>{
            'error': <String, Object?>{
              'code': 'forbidden',
              'message': 'This show needs a ticket',
              'details': <String, Object?>{
                'reason': 'ticket_required',
                'event_id': 'event-9',
              },
            },
          });
        });
        final err = await LiveRepositoryApi(
          dio: rig.dio,
        ).stream('s1').then<Object?>((_) => null, onError: (Object e) => e);
        expect(err, isA<LiveTicketRequired>());
        final ticket = err! as LiveTicketRequired;
        expect(ticket.eventId, 'event-9');
        expect(ticket.title, 'Opening Night');
        expect(ticket.reason, 'ticket_required');
        expect(isNoAccess(ticket), isTrue);
      },
    );

    test('another refusal on join stays a plain no-access error', () async {
      final rig = RecordingDio((o, _) {
        if (o.method == 'GET') {
          return jsonReply(200, <String, Object?>{
            'id': 's1',
            'host': _host(),
            'title': 'Show',
            'status': 'live',
          });
        }
        return jsonReply(403, <String, Object?>{
          'error': <String, Object?>{
            'code': 'forbidden',
            'message': 'no',
            'details': <String, Object?>{'reason': 'suspended'},
          },
        });
      });
      final err = await LiveRepositoryApi(
        dio: rig.dio,
      ).stream('s1').then<Object?>((_) => null, onError: (Object e) => e);
      expect(err, isA<NoAccessError>());
      expect(err, isNot(isA<LiveTicketRequired>()));
    });

    test(
      'a stream payload maps access and load onto the domain stream',
      () async {
        final rig = RecordingDio((o, _) {
          if (o.method == 'GET') {
            return jsonReply(200, <String, Object?>{
              'id': 's1',
              'host': _host(),
              'title': 'Show',
              'status': 'live',
              'access': 'ticketed',
              'current_look_id': 'look-2',
              'load': <String, Object?>{'level': 'busy', 'chat': 'open'},
            });
          }
          return jsonReply(200, <String, Object?>{
            'playback': <String, Object?>{'manifest_url': 'https://m/x.m3u8'},
          });
        });
        final stream = await LiveRepositoryApi(dio: rig.dio).stream('s1');
        expect(stream.access, LiveAccess.ticketed);
        expect(stream.currentLookId, 'look-2');
        expect(stream.load.level, LiveLoadLevel.busy);
        expect(stream.manifestUrl, 'https://m/x.m3u8');
        expect(stream.state, LiveState.live);
      },
    );
  });
}
