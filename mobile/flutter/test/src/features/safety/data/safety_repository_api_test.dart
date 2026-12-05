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

  test('the API names no messaging restriction', () async {
    final rig = RecordingDio((o, _) => jsonReply(200, {}));
    expect(
      await SafetyRepositoryApi(dio: rig.dio).restrictionFor('noor'),
      isNull,
    );
  });
}
