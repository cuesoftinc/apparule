import 'package:apparule/src/core/data/api_errors.dart';
import 'package:apparule/src/features/live_events/data/live_repository_api.dart';
import 'package:apparule/src/features/live_events/domain/live_event.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../../helpers/recording_dio.dart';

Map<String, Object?> _person(String username, {bool designer = true}) => {
  'id': 'id-$username',
  'username': username,
  'display_name': 'Name $username',
  'avatar_url': null,
  'is_designer': designer,
  'verified': false,
};

Map<String, Object?> _event(
  String id, {
  String status = 'published',
  Map<String, Object?>? live,
  String ends = '2999-01-01T22:00:00Z',
  bool host = false,
}) => {
  'id': id,
  'kind': 'runway_show',
  'title': 'Night Market',
  'description': 'An evening of Ankara.',
  'starts_at': '2999-01-01T20:00:00Z',
  'ends_at': ends,
  'timezone': 'UTC',
  'venue': {'name': 'Landmark Centre', 'city': 'Lagos', 'country': 'NG'},
  'online': false,
  'host': _person('kola'),
  'status': status,
  'going_count': 128,
  'interested_count': 342,
  'live': ?live,
  'is_host': host ? true : null,
  'host_followed': true,
  'share_url': '/e/$id',
};

void main() {
  group('LiveRepositoryApi host calls', () {
    late RecordingDio rig;
    late LiveRepositoryApi repo;
    var ingestStatus = 200;

    ResponseBody handle(RequestOptions o, String body) {
      switch ('${o.method} ${o.path}') {
        case 'POST /api/v1/live/l1/ingest':
          return ingestStatus == 202
              ? ResponseBody.fromString('', 202)
              : jsonReply(200, {
                  'url': 'rtmp://192.168.100.28:1935/live',
                  'stream_key': 'abc?key=secret',
                });
        case 'POST /api/v1/live/l1/start':
          return jsonReply(200, {
            'id': 'l1',
            'host': _person('zainab'),
            'title': 'Fittings',
            'status': 'live',
            'viewers': 3,
            'reactions': {'heart': 7, 'fire': 2},
          });
        case 'GET /api/v1/live/l1/summary':
          return jsonReply(200, {
            'status': 'ended',
            'duration_s': 2538,
            'peak_viewers': 1400,
            'unique_viewers': 2400,
            'comment_count': 318,
            'heart_count': 4100,
            'replay': {'state': 'processing'},
          });
        case 'GET /api/v1/live/cut/summary':
          return jsonReply(200, {
            'status': 'cut',
            'duration_s': 10,
            'peak_viewers': 1,
            'unique_viewers': 1,
            'comment_count': 0,
            'heart_count': 0,
            'replay': {'state': 'none'},
          });
        case 'POST /api/v1/live/l1/reactions':
          return ResponseBody.fromString('', 204);
        case 'POST /api/v1/live/l1/replay':
          return jsonReply(202, {'id': 'post-1'});
        case 'POST /api/v1/live/denied/ingest':
          return jsonReply(403, {
            'error': {
              'code': 'forbidden',
              'message': 'Live is for designers aged 18 and over',
              'details': {'reason': 'age_band'},
            },
          });
      }
      return jsonReply(500, {'unexpected': '${o.method} ${o.path}'});
    }

    setUp(() {
      ingestStatus = 200;
      rig = RecordingDio(handle);
      repo = LiveRepositoryApi(dio: rig.dio);
    });

    test('the ingest address joins the url and the key', () async {
      final ingest = await repo.ingest('l1');
      expect(ingest!.url, 'rtmp://192.168.100.28:1935/live');
      expect(
        ingest.publishUrl,
        'rtmp://192.168.100.28:1935/live/abc?key=secret',
      );
    });

    test('a channel that is still opening has no address yet', () async {
      ingestStatus = 202;
      expect(await repo.ingest('l1'), isNull);
    });

    test('a host under 18 is refused with the reason', () async {
      await expectLater(
        repo.ingest('denied'),
        throwsA(
          isA<NoAccessError>().having((e) => e.reason, 'reason', 'age_band'),
        ),
      );
    });

    test('start moves the stream to live and carries its reactions', () async {
      final stream = await repo.start('l1');
      expect(stream.state, LiveState.live);
      expect(stream.reactions, <String, int>{'heart': 7, 'fire': 2});
      expect(stream.hostId, 'id-zainab');
    });

    test('the summary reads the totals and the replay state', () async {
      final summary = await repo.summary('l1');
      expect(summary.durationSeconds, 2538);
      expect(summary.unique, 2400);
      expect(summary.peak, 1400);
      expect(summary.comments, 318);
      expect(summary.hearts, 4100);
      expect(summary.replay, ReplayState.processing);
      expect(summary.cut, isFalse);
      expect((await repo.summary('cut')).cut, isTrue);
    });

    test('a reaction posts its kind and count', () async {
      await repo.react('l1', 'fire', count: 3);
      expect(rig.requests.last.body, contains('"kind":"fire"'));
      expect(rig.requests.last.body, contains('"count":3'));
    });

    test('posting the replay asks the engine for the replay post', () async {
      await repo.publishReplay('l1');
      expect(rig.requests.last.options.path, '/api/v1/live/l1/replay');
    });
  });

  group('EventRepositoryApi page and guests', () {
    late RecordingDio rig;
    late EventRepositoryApi repo;

    ResponseBody handle(RequestOptions o, String body) {
      switch ('${o.method} ${o.path}') {
        case 'GET /api/v1/events/live':
          return jsonReply(
            200,
            _event('live', live: {'stream_id': 's1', 'status': 'live'}),
          );
        case 'GET /api/v1/events/cancelled':
          return jsonReply(200, _event('cancelled', status: 'cancelled'));
        case 'GET /api/v1/events/over':
          return jsonReply(
            200,
            _event('over', ends: '2020-01-01T22:00:00Z'),
          );
        case 'GET /api/v1/events/mine':
          return jsonReply(200, _event('mine', host: true));
        case 'GET /api/v1/events/e1/attendees':
          return jsonReply(200, {
            'items': [
              {
                'account': _person('nneka'),
                'state': o.queryParameters['state'],
                'created_at': '2026-12-05T10:00:00Z',
                'followed': true,
              },
              {
                'account': _person('chidi', designer: false),
                'state': o.queryParameters['state'],
                'created_at': '2026-12-05T10:01:00Z',
                'followed': false,
              },
            ],
            'next_cursor': null,
          });
        case 'GET /api/v1/events/e1.ics':
          return ResponseBody.fromString(
            'BEGIN:VCALENDAR\r\nEND:VCALENDAR\r\n',
            200,
            headers: <String, List<String>>{
              Headers.contentTypeHeader: <String>['text/calendar'],
            },
          );
        case 'POST /api/v1/events':
          return jsonReply(201, {..._event('e9'), 'status': 'draft'});
        case 'PATCH /api/v1/events/e9':
          return jsonReply(200, _event('e9'));
      }
      return jsonReply(500, {'unexpected': '${o.method} ${o.path}'});
    }

    setUp(() {
      rig = RecordingDio(handle);
      repo = EventRepositoryApi(dio: rig.dio);
    });

    test('the page carries the about text, counts, host and follow', () async {
      final event = await repo.event('mine');
      expect(event.description, 'An evening of Ankara.');
      expect(event.going, 128);
      expect(event.interested, 342);
      expect(event.place, 'Landmark Centre, Lagos');
      expect(event.isHost, isTrue);
      expect(event.hostFollowed, isTrue);
      expect(event.hostId, 'id-kola');
      expect(event.shareUrl, '/e/mine');
      expect(event.status, EventStatus.upcoming);
    });

    test('the day state is live, cancelled, ended or upcoming', () async {
      final live = await repo.event('live');
      expect(live.status, EventStatus.live);
      expect(live.liveId, 's1');
      expect((await repo.event('cancelled')).status, EventStatus.cancelled);
      expect((await repo.event('over')).status, EventStatus.ended);
    });

    test('the guest list asks for going or interested', () async {
      final going = (await repo.guestsPage('e1', going: true)).items;
      expect(going.map((g) => g.username), <String>['nneka', 'chidi']);
      expect(going.every((g) => g.going), isTrue);
      expect(going.first.following, isTrue);
      expect(going.first.isDesigner, isTrue);
      expect(going.last.isDesigner, isFalse);
      final interested = (await repo.guestsPage('e1', going: false)).items;
      expect(interested.any((g) => g.going), isFalse);
      expect(
        rig.requests.last.options.queryParameters['state'],
        'interested',
      );
    });

    test('the calendar is the engine file text', () async {
      expect(await repo.calendar('e1'), startsWith('BEGIN:VCALENDAR'));
    });

    test('creating sends the week, the about text and the end', () async {
      await repo.create(
        title: 'Night Market',
        startsAt: DateTime.utc(2999, 1, 1, 19),
        endsAt: DateTime.utc(2999, 1, 1, 23),
        venue: 'Landmark Centre',
        city: 'Lagos',
        description: 'About it',
        fashionWeekId: 'africa-fashion-week-nigeria',
      );
      final post = rig.requests.firstWhere((r) => r.options.method == 'POST');
      expect(
        post.body,
        contains('"fashion_week":"africa-fashion-week-nigeria"'),
      );
      expect(post.body, contains('"description":"About it"'));
      expect(post.body, contains('"ends_at":"2999-01-01T23:00:00.000Z"'));
    });
  });
}
