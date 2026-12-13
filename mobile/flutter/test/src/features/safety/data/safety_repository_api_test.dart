import 'package:apparule/src/core/data/api_errors.dart';
import 'package:apparule/src/features/feed/domain/report_reason.dart';
import 'package:apparule/src/features/safety/data/safety_repository_api.dart';
import 'package:apparule/src/features/safety/domain/report_subject.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../../helpers/recording_dio.dart';

void main() {
  test('a report sends the subject kind, id and reason', () async {
    final rig = RecordingDio((o, _) => jsonReply(201, {'id': 'rep-1'}));
    await SafetyRepositoryApi(dio: rig.dio).report(
      const ReportSubject(ReportSubjectKind.reel, 'reel-1'),
      ReportReason.misleadingAd,
      detail: 'looks fake',
    );
    final sent = rig.requests.single;
    expect(sent.options.path, '/api/v1/reports');
    expect(sent.body, contains('"subject_kind":"reel"'));
    expect(sent.body, contains('"subject_id":"reel-1"'));
    expect(sent.body, contains('"reason":"misleading_ad"'));
    expect(sent.body, contains('"detail":"looks fake"'));
  });

  test('a report on something gone is a not-found', () async {
    final rig = RecordingDio(
      (o, _) => jsonReply(404, {
        'error': {
          'code': 'not_found',
          'message': 'gone',
          'details': <String, Object?>{},
        },
      }),
    );
    await expectLater(
      SafetyRepositoryApi(dio: rig.dio).report(
        const ReportSubject(ReportSubjectKind.story, 's1'),
        ReportReason.spam,
      ),
      throwsA(isA<StateError>()),
    );
  });

  test('reporting too often is rate-limited', () async {
    final rig = RecordingDio(
      (o, _) => jsonReply(429, {
        'error': {
          'code': 'rate_limited',
          'message': 'slow',
          'details': <String, Object?>{},
        },
      }),
    );
    await expectLater(
      SafetyRepositoryApi(dio: rig.dio).report(
        const ReportSubject(ReportSubjectKind.post, 'p1'),
        ReportReason.spam,
      ),
      throwsA(isA<RateLimitedError>()),
    );
  });

  test('block and unblock call the blocks route with the username', () async {
    final rig = RecordingDio((o, _) => ResponseBody.fromString('', 204));
    final repo = SafetyRepositoryApi(dio: rig.dio);
    await repo.block('noor');
    await repo.unblock('noor');
    expect(
      rig.requests.map((r) => '${r.options.method} ${r.options.path}'),
      <String>['POST /api/v1/blocks/noor', 'DELETE /api/v1/blocks/noor'],
    );
  });

  test('isBlocked reads the blocked list', () async {
    final rig = RecordingDio(
      (o, _) => jsonReply(200, {
        'items': [
          {
            'account': {'id': 'a1', 'username': 'noor', 'display_name': 'Noor'},
            'blocked_at': '2026-12-05T10:00:00Z',
          },
        ],
        'next_cursor': null,
      }),
    );
    final repo = SafetyRepositoryApi(dio: rig.dio);
    expect(await repo.isBlocked('noor'), isTrue);
    expect(await repo.isBlocked('kente'), isFalse);
  });

  test(
    'a live comment goes out as subject live with its prefixed id',
    () async {
      final rig = RecordingDio((o, _) => jsonReply(201, {'id': 'rep-2'}));
      await SafetyRepositoryApi(dio: rig.dio).report(
        const ReportSubject(ReportSubjectKind.liveComment, 'c9'),
        ReportReason.harassment,
      );
      final sent = rig.requests.single.body;
      expect(sent, contains('"subject_kind":"live"'));
      expect(sent, contains('"subject_id":"live_comment:c9"'));
    },
  );

  test('the blocked list reads a page at a time, newest first', () async {
    final rig = RecordingDio((o, _) {
      final second = o.queryParameters['cursor'] == 'p2';
      return jsonReply(200, {
        'items': [
          {
            'account': second
                ? {'id': 'a2', 'username': 'kente', 'display_name': 'Kente'}
                : {
                    'id': 'a1',
                    'username': 'noor',
                    'display_name': 'Noor Atelier',
                    'avatar_url': 'https://cdn.example/noor.jpg',
                  },
            'blocked_at': second
                ? '2026-12-01T10:00:00Z'
                : '2026-12-05T10:00:00Z',
          },
        ],
        'next_cursor': second ? null : 'p2',
      });
    });
    final repository = SafetyRepositoryApi(dio: rig.dio);
    final first = await repository.blockedPage();
    expect(first.nextCursor, 'p2');
    final second = await repository.blockedPage(cursor: first.nextCursor);
    expect(second.nextCursor, isNull);
    final list = <BlockedAccount>[...first.items, ...second.items];
    expect(rig.requests.map((r) => r.options.path).toSet(), {'/api/v1/blocks'});
    expect(rig.requests.first.options.queryParameters['limit'], 20);
    expect(list.map((a) => a.username), <String>['noor', 'kente']);
    expect(list.first.displayName, 'Noor Atelier');
    expect(list.first.avatarUrl, 'https://cdn.example/noor.jpg');
    expect(list.last.blockedAt.toUtc(), DateTime.utc(2026, 12, 1, 10));
  });

  test('the API names no messaging restriction', () async {
    final rig = RecordingDio((o, _) => jsonReply(200, {}));
    expect(
      await SafetyRepositoryApi(dio: rig.dio).restrictionFor('noor'),
      isNull,
    );
  });

  test('the restriction is the date GET /me carries', () async {
    final restricted = RecordingDio(
      (o, _) => jsonReply(200, {
        'id': 'a1',
        'messaging_restricted_until': '2026-12-12T09:00:00Z',
      }),
    );
    final until = (await SafetyRepositoryApi(
      dio: restricted.dio,
    ).restrictionFor('anyone'))?.until;
    expect(restricted.requests.single.options.path, '/api/v1/me');
    expect(until?.toUtc(), DateTime.utc(2026, 12, 12, 9));

    final free = RecordingDio(
      (o, _) =>
          jsonReply(200, {'id': 'a1', 'messaging_restricted_until': null}),
    );
    expect(
      await SafetyRepositoryApi(dio: free.dio).restrictionFor('x'),
      isNull,
    );
  });

  test('Ask for Review posts to the restriction review route', () async {
    final rig = RecordingDio(
      (o, _) => jsonReply(200, {'status': 'in_review', 'asked_at': 'x'}),
    );
    await SafetyRepositoryApi(dio: rig.dio).askForReview();
    expect(rig.requests.single.options.method, 'POST');
    expect(rig.requests.single.options.path, '/api/v1/me/restriction/review');
  });

  test('an item under review reads its stage and picture', () async {
    final rig = RecordingDio(
      (o, _) => jsonReply(200, {
        'id': 'st1',
        'kind': 'story',
        'title': 'Ivory set',
        'posted_at': '2026-12-06T10:00:00Z',
        'thumb_url': 'https://cdn.example.com/t.jpg',
        'step': 2,
        'steps': 4,
      }),
    );
    final item = await SafetyRepositoryApi(dio: rig.dio).reviewItem('st1');
    expect(rig.requests.single.options.path, '/api/v1/me/under-review/st1');
    expect(item.story, isTrue);
    expect(item.title, 'Ivory set');
    expect((item.step, item.steps), (2, 4));
    expect(item.imageUrl, 'https://cdn.example.com/t.jpg');
  });

  test('an item that is not yours reads as no access', () async {
    final rig = RecordingDio(
      (o, _) => jsonReply(404, {
        'error': {
          'code': 'not_found',
          'message': 'gone',
          'details': <String, Object?>{},
        },
      }),
    );
    await expectLater(
      SafetyRepositoryApi(dio: rig.dio).reviewItem('other'),
      throwsA(isA<NoAccessError>()),
    );
  });

  test('the list of items under review reads every row', () async {
    final rig = RecordingDio(
      (o, _) => jsonReply(200, {
        'items': [
          {
            'id': 'p1',
            'kind': 'post',
            'title': '',
            'posted_at': '2026-12-06T10:00:00Z',
            'thumb_url': null,
            'step': 2,
            'steps': 4,
          },
          {
            'id': 's1',
            'kind': 'story',
            'title': 'Ivory set',
            'posted_at': '2026-12-06T11:00:00Z',
            'thumb_url': null,
            'step': 2,
            'steps': 4,
          },
        ],
        'next_cursor': null,
      }),
    );
    final items = await SafetyRepositoryApi(dio: rig.dio).underReview();
    expect(rig.requests.first.options.path, '/api/v1/me/under-review');
    expect(items.map((i) => i.id), <String>['p1', 's1']);
    expect(items.map((i) => i.story), <bool>[false, true]);
  });
}
