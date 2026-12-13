import 'dart:convert';

import 'package:apparule/src/core/data/api_errors.dart';
import 'package:apparule/src/features/live_events/data/live_repository_api.dart';
import 'package:apparule/src/features/live_events/domain/live_event.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../../helpers/recording_dio.dart';

Map<String, Object?> _host(String username) => {
  'id': 'id-$username',
  'username': username,
  'display_name': 'Host $username',
  'avatar_url': 'https://cdn.example.com/$username.jpg',
  'is_designer': true,
  'verified': true,
};

Map<String, Object?> _event(String id, {String? rsvp, int going = 3}) => {
  'id': id,
  'kind': 'runway_show',
  'title': 'Show $id',
  'cover_url': null,
  'starts_at': '2026-12-05T20:00:00Z',
  'ends_at': '2026-12-05T22:00:00Z',
  'timezone': 'Africa/Dakar',
  'venue': {'name': 'Hall', 'city': 'Dakar', 'country': 'Senegal'},
  'online': false,
  'host': _host('awa'),
  'fashion_week': {'id': 'fw', 'slug': 'dakar-fashion-week', 'name': 'DFW'},
  'status': 'published',
  'going_count': going,
  'interested_count': 0,
  'my_rsvp': ?(rsvp == null ? null : {'state': rsvp}),
};

ResponseBody _empty() => ResponseBody.fromString('', 204);

void main() {
  group('LiveRepositoryApi', () {
    ResponseBody handle(RequestOptions o, String body) {
      switch ('${o.method} ${o.path}') {
        case 'GET /api/v1/live':
          return jsonReply(200, {
            'now': [
              {
                'id': 'l1',
                'host': _host('aisha'),
                'title': 'Fittings',
                'status': 'live',
                'cover_url': null,
                'started_at': '2026-12-05T18:00:00Z',
                'viewers': 12,
              },
            ],
            'upcoming': [
              {
                'id': 'l2',
                'host': _host('iyabo'),
                'title': 'Runway',
                'status': 'scheduled',
                'scheduled_at': '2026-12-06T18:00:00Z',
                'event_id': 'e1',
              },
            ],
            'replays': [
              {
                'id': 'rp1',
                'kind': 'replay',
                'designer': _host('awa'),
                'caption': 'Replay of the show',
                'duration_ms': 60000,
                'view_count': 40,
                'playback': {
                  'state': 'ready',
                  'poster_url': 'https://cdn.example.com/rp1.jpg',
                },
                'created_at': '2026-12-04T20:00:00Z',
              },
            ],
            'next_cursor': null,
          });
        case 'GET /api/v1/live/l1':
          return jsonReply(200, {
            'id': 'l1',
            'host': _host('aisha'),
            'title': 'Fittings',
            'status': 'live',
            'viewers': 13,
          });
        case 'POST /api/v1/live/l1/join':
          return jsonReply(200, {
            'playback': {
              'manifest_url': 'https://cdn.example.com/live/l1.m3u8',
            },
          });
        case 'POST /api/v1/live/l2/join':
          return _empty();
        case 'GET /api/v1/live/l1/comments':
          return jsonReply(200, {
            'items': [
              {
                'id': 'c1',
                'author': _host('aisha'),
                'body': 'Welcome',
                'created_at': '2026-12-05T18:01:00Z',
              },
              {
                'id': 'c2',
                'author': _host('chinedu'),
                'body': 'Price in pounds?',
                'created_at': '2026-12-05T18:02:00Z',
              },
            ],
            'next_cursor': 'c2',
          });
        case 'POST /api/v1/live/l1/comments':
          return jsonReply(201, {
            'id': 'c3',
            'author': _host('viewer'),
            'body': 'Hello',
            'created_at': '2026-12-05T18:03:00Z',
          });
        case 'POST /api/v1/live':
          return jsonReply(201, {
            'id': 'l9',
            'host': _host('viewer'),
            'title': 'My show',
            'status': 'preparing',
          });
        case 'POST /api/v1/live/l9/end':
          return jsonReply(200, {});
        case 'GET /api/v1/live/l2':
          return jsonReply(200, {
            'id': 'l2',
            'host': _host('iyabo'),
            'title': 'Runway',
            'status': 'live',
          });
        case 'GET /api/v1/live/l9':
          return jsonReply(200, {
            'id': 'l9',
            'host': _host('viewer'),
            'title': 'My show',
            'status': 'ended',
          });
        case 'GET /api/v1/live/gone':
          return jsonReply(410, {
            'error': {
              'code': 'gone',
              'message': 'ended',
              'details': <String, Object?>{},
            },
          });
      }
      return jsonReply(500, {'unexpected': '${o.method} ${o.path}'});
    }

    late RecordingDio rig;
    late LiveRepositoryApi repo;
    setUp(() {
      rig = RecordingDio(handle);
      repo = LiveRepositoryApi(dio: rig.dio);
    });

    test('liveNow lists live, upcoming then replays', () async {
      final streams = await repo.liveNow();
      expect(streams.map((s) => s.state), <LiveState>[
        LiveState.live,
        LiveState.upcoming,
        LiveState.replay,
      ]);
      expect(streams.first.watching, 12);
      expect(streams.first.posterAsset, 'https://cdn.example.com/aisha.jpg');
      expect(streams[1].eventId, 'e1');
      expect(streams[1].startsAt?.toUtc(), DateTime.utc(2026, 12, 6, 18));
      expect(streams[2].posterAsset, 'https://cdn.example.com/rp1.jpg');
    });

    test('opening a live stream counts the viewer once', () async {
      await repo.stream('l1');
      await repo.stream('l1');
      final joins = rig.requests.where(
        (r) => r.options.path == '/api/v1/live/l1/join',
      );
      expect(joins, hasLength(1));
    });

    test(
      'joining hands back the live manifest, kept for later reads',
      () async {
        final first = await repo.stream('l1');
        final again = await repo.stream('l1');
        expect(first.manifestUrl, 'https://cdn.example.com/live/l1.m3u8');
        expect(again.manifestUrl, first.manifestUrl);
      },
    );

    test(
      'a join with no playback body leaves the stream without a manifest',
      () async {
        final stream = await repo.stream('l2');
        expect(stream.state, LiveState.live);
        expect(stream.manifestUrl, isNull);
      },
    );

    test(
      'a kept manifest is read again before its signature runs out',
      () async {
        var clock = DateTime.utc(2026, 12, 6, 18);
        final timed = LiveRepositoryApi(dio: rig.dio, now: () => clock);
        int joins() => rig.requests
            .where((r) => r.options.path == '/api/v1/live/l1/join')
            .length;
        await timed.stream('l1');
        clock = clock.add(const Duration(minutes: 44));
        final kept = await timed.stream('l1');
        expect(kept.manifestUrl, 'https://cdn.example.com/live/l1.m3u8');
        expect(joins(), 1);
        clock = clock.add(const Duration(minutes: 2));
        final fresh = await timed.stream('l1');
        expect(fresh.manifestUrl, 'https://cdn.example.com/live/l1.m3u8');
        expect(joins(), 2);
      },
    );

    test('a join that handed back no manifest is tried again', () async {
      await repo.stream('l2');
      final again = await repo.stream('l2');
      final joins = rig.requests.where(
        (r) => r.options.path == '/api/v1/live/l2/join',
      );
      expect(joins, hasLength(2));
      expect(again.manifestUrl, isNull);
    });

    test('an ended stream is a gone failure', () async {
      await expectLater(repo.stream('gone'), throwsA(isA<ApiFailure>()));
    });

    test('comments mark the host', () async {
      final comments = await repo.comments('l1');
      expect(comments.map((c) => c.isHost), <bool>[true, false]);
      expect(comments.first.text, 'Welcome');
    });

    test('sending a comment posts the body', () async {
      final comment = await repo.sendComment('l1', 'Hello');
      expect(comment.id, 'c3');
      expect(rig.requests.last.body, contains('"body":"Hello"'));
    });

    test('going live creates a stream and end reads it back ended', () async {
      final stream = await repo.goLive(title: 'My show');
      expect(stream.id, 'l9');
      expect(stream.state, LiveState.upcoming);
      final ended = await repo.end('l9');
      expect(ended.state, LiveState.ended);
    });
  });

  group('EventRepositoryApi', () {
    late RecordingDio rig;
    late EventRepositoryApi repo;
    var rsvpState = <String, Object?>{};

    ResponseBody handle(RequestOptions o, String body) {
      switch ('${o.method} ${o.path}') {
        case 'GET /api/v1/events':
          return jsonReply(200, {
            'items': [_event('e1'), _event('e2', rsvp: 'going')],
            'next_cursor': null,
          });
        case 'GET /api/v1/events/e1':
          return jsonReply(
            200,
            _event('e1', rsvp: rsvpState['state'] as String?),
          );
        case 'POST /api/v1/events/e1/rsvp':
          rsvpState = {'state': 'going'};
          return jsonReply(200, _event('e1', rsvp: 'going', going: 4));
        case 'DELETE /api/v1/events/e1/rsvp':
          rsvpState = {};
          return _empty();
        case 'GET /api/v1/events/e1/attendees':
          return jsonReply(200, {
            'items': [
              {
                'account': _host('chinedu'),
                'state': 'going',
                'created_at': '2026-12-05T10:00:00Z',
              },
            ],
            'next_cursor': null,
          });
        case 'POST /api/v1/events':
          return jsonReply(201, {..._event('e9'), 'status': 'draft'});
        case 'PATCH /api/v1/events/e9':
          return jsonReply(200, _event('e9'));
        case 'GET /api/v1/fashion-weeks':
          return jsonReply(200, {
            'items': [
              {
                'id': 'fw',
                'slug': 'dakar-fashion-week',
                'name': 'Dakar Fashion Week',
                'city': 'Dakar',
                'country': 'Senegal',
                'starts_on': '2026-12-01',
                'ends_on': '2026-12-06',
              },
            ],
            'next_cursor': null,
          });
        case 'GET /api/v1/fashion-weeks/dakar-fashion-week':
          return jsonReply(200, {
            'id': 'fw',
            'slug': 'dakar-fashion-week',
            'name': 'Dakar Fashion Week',
            'city': 'Dakar',
            'country': 'Senegal',
            'starts_on': '2026-12-01',
            'ends_on': '2026-12-06',
            'pictures': [
              {'kind': 'runway', 'url': 'https://cdn.example.com/run.jpg'},
              {'kind': 'backstage', 'url': 'https://cdn.example.com/back.jpg'},
              {'kind': 'stage', 'url': 'https://cdn.example.com/other.jpg'},
            ],
          });
        case 'GET /api/v1/events/none':
          return jsonReply(404, {
            'error': {
              'code': 'not_found',
              'message': 'none',
              'details': <String, Object?>{},
            },
          });
      }
      return jsonReply(500, {'unexpected': '${o.method} ${o.path}'});
    }

    setUp(() {
      rsvpState = {};
      rig = RecordingDio(handle);
      repo = EventRepositoryApi(dio: rig.dio);
    });

    test('myEvents lists what the server returns for mine', () async {
      final mine = await repo.myEvents();
      expect(mine.map((e) => e.id), <String>['e1', 'e2']);
      final page = await repo.myEventsPage();
      expect(page.items.map((e) => e.id), <String>['e1', 'e2']);
    });

    test('events map the venue, host, week and my RSVP', () async {
      final events = await repo.events(fashionWeekId: 'dakar-fashion-week');
      expect(events.first.venue, 'Hall');
      expect(events.first.city, 'Dakar');
      expect(events.first.hostName, 'Host awa');
      expect(events.first.fashionWeekId, 'dakar-fashion-week');
      expect(events.first.rsvp, Rsvp.notGoing);
      expect(events.last.rsvp, Rsvp.going);
      expect(
        rig.requests.single.options.queryParameters['fashion_week'],
        'dakar-fashion-week',
      );
    });

    test('going posts the state, and not-going removes the RSVP', () async {
      final going = await repo.rsvp('e1', Rsvp.going);
      expect(going.rsvp, Rsvp.going);
      expect(going.going, 4);
      expect(rig.requests.last.body, contains('"state":"going"'));
      final none = await repo.rsvp('e1', Rsvp.notGoing);
      expect(none.rsvp, Rsvp.notGoing);
      expect(
        rig.requests.map((r) => r.options.method),
        containsAllInOrder(<String>['POST', 'DELETE', 'GET']),
      );
    });

    test('an unknown event is a not-found', () async {
      await expectLater(repo.event('none'), throwsA(isA<StateError>()));
    });

    test('attendees are usernames', () async {
      expect(await repo.attendees('e1'), <String>['chinedu']);
    });

    test('create makes a draft then publishes it', () async {
      final event = await repo.create(
        title: 'Pop-up',
        startsAt: DateTime.utc(2026, 12, 20, 18),
        venue: 'Hall',
        city: 'Lagos',
      );
      expect(event.id, 'e9');
      expect(
        rig.requests.map((r) => '${r.options.method} ${r.options.path}'),
        <String>['POST /api/v1/events', 'PATCH /api/v1/events/e9'],
      );
      expect(rig.requests.first.body, contains('"title":"Pop-up"'));
      expect(rig.requests.last.body, contains('"status":"published"'));
    });

    // events.go checkEventWrite: a host designer under 18 may set no venue,
    // so their event goes up online with no venue at all.
    test('an online event sends online and no venue', () async {
      await repo.create(
        title: 'Live Fitting',
        startsAt: DateTime.utc(2026, 12, 20, 18),
        venue: '',
        city: '',
        online: true,
      );
      final body = jsonDecode(rig.requests.first.body) as Map<String, Object?>;
      expect(body['online'], isTrue);
      expect(body.containsKey('venue'), isFalse);
    });

    test(
      'a venue event sends the venue with its country and no online',
      () async {
        await repo.create(
          title: 'Pop-up',
          startsAt: DateTime.utc(2026, 12, 20, 18),
          venue: 'Hall',
          city: 'Accra',
          country: 'GH',
        );
        final body =
            jsonDecode(rig.requests.first.body) as Map<String, Object?>;
        expect(body.containsKey('online'), isFalse);
        expect(body['venue'], <String, Object?>{
          'name': 'Hall',
          'city': 'Accra',
          'country': 'GH',
        });
      },
    );

    test('fashion weeks use the slug as the id', () async {
      final weeks = await repo.fashionWeeks();
      expect(weeks.single.id, 'dakar-fashion-week');
      expect(weeks.single.first, DateTime(2026, 12));
      final week = await repo.fashionWeek('dakar-fashion-week');
      expect(week.name, 'Dakar Fashion Week');
    });

    test(
      'a week page carries its strip in order and drops an unknown slot',
      () async {
        expect((await repo.fashionWeeks()).single.pictures, isEmpty);
        final week = await repo.fashionWeek('dakar-fashion-week');
        expect(week.pictures.map((p) => p.kind), <FashionWeekPictureKind>[
          FashionWeekPictureKind.runway,
          FashionWeekPictureKind.backstage,
        ]);
        expect(week.pictures.first.url, 'https://cdn.example.com/run.jpg');
      },
    );
  });
}
