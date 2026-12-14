import 'dart:convert';

import 'package:apparule/src/core/data/api_errors.dart';
import 'package:apparule/src/features/auth/data/age_consent_repository_api.dart';
import 'package:apparule/src/features/auth/domain/parent_consent.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../../helpers/recording_dio.dart';

void main() {
  test('an adult answer is recorded on the account', () async {
    final rig = RecordingDio(
      (options, body) => jsonReply(200, <String, Object?>{}),
    );
    await AgeConsentRepositoryApi(dio: rig.dio).confirmAdult();

    final request = rig.requests.single;
    expect(request.options.method, 'PUT');
    expect(request.options.path, '/api/v1/me/age-band');
    expect(jsonDecode(request.body), <String, Object?>{'band': '18_plus'});
  });

  test('a 13 to 17 answer sends the parent or guardian address', () async {
    final rig = RecordingDio(
      (options, body) => jsonReply(200, <String, Object?>{}),
    );
    await AgeConsentRepositoryApi(
      dio: rig.dio,
    ).requestParentConsent('parent@example.com', parentName: 'Ada Parent');

    expect(rig.requests.single.options.path, '/api/v1/me/age-band');
    expect(jsonDecode(rig.requests.single.body), <String, Object?>{
      'band': '13_17',
      'parent_consent': true,
      'parent_email': 'parent@example.com',
      'parent_name': 'Ada Parent',
    });
  });

  test('reads the parent approval off the account', () async {
    Future<ParentConsentStatus?> statusWith(Object? consent) =>
        AgeConsentRepositoryApi(
          dio: RecordingDio(
            (options, body) => jsonReply(200, <String, Object?>{
              'id': 'a1',
              'age_band': consent == null ? '18_plus' : '13_17',
              'parent_consent': consent,
            }),
          ).dio,
        ).parentConsent();

    expect(await statusWith(null), isNull);
    final pending = await statusWith(<String, Object?>{
      'state': 'pending',
      'parent_email': 'mum@example.com',
      'sent_at': '2026-12-07T10:00:00Z',
      'expires_at': '2026-12-14T10:00:00Z',
      'expired': false,
    });
    expect(pending?.state, ParentConsentState.pending);
    expect(pending?.parentEmail, 'mum@example.com');
    expect(pending?.expiresAt, DateTime.utc(2026, 12, 14, 10));
    expect(pending?.waiting, isTrue);
    final approved = await statusWith(<String, Object?>{'state': 'approved'});
    expect(approved?.waiting, isFalse);
    final expired = await statusWith(<String, Object?>{
      'state': 'pending',
      'expired': true,
    });
    expect(expired?.expired, isTrue);
  });

  test('a new link posts the address and returns the new state', () async {
    final rig = RecordingDio(
      (options, body) => jsonReply(200, <String, Object?>{
        'parent_consent': <String, Object?>{
          'state': 'pending',
          'parent_email': 'dad@example.com',
        },
      }),
    );
    final status = await AgeConsentRepositoryApi(
      dio: rig.dio,
    ).sendParentConsent('dad@example.com', parentName: 'Dad Ade');

    expect(rig.requests.single.options.method, 'POST');
    expect(rig.requests.single.options.path, '/api/v1/me/parent-consent');
    expect(jsonDecode(rig.requests.single.body), <String, Object?>{
      'parent_email': 'dad@example.com',
      'parent_name': 'Dad Ade',
    });
    expect(status?.parentEmail, 'dad@example.com');
  });

  test('a too-soon new link surfaces as rate limited', () async {
    final rig = RecordingDio(
      (options, body) => jsonReply(429, <String, Object?>{
        'error': <String, Object?>{'code': 'rate_limited', 'message': 'wait'},
      }),
    );
    await expectLater(
      AgeConsentRepositoryApi(
        dio: rig.dio,
      ).sendParentConsent('d@example.com', parentName: 'Dad Ade'),
      throwsA(isA<RateLimitedError>()),
    );
  });

  test('the step is done once the account carries a band', () async {
    Future<bool> doneWith(Object? band) => AgeConsentRepositoryApi(
      dio: RecordingDio(
        (options, body) =>
            jsonReply(200, <String, Object?>{'id': 'a1', 'age_band': band}),
      ).dio,
    ).isDone();

    expect(await doneWith(null), isFalse);
    expect(await doneWith('18_plus'), isTrue);
    expect(await doneWith('13_17'), isTrue);
  });

  test('the body step is owed to an adult until a body is chosen or the '
      'step skipped', () async {
    Future<bool> owedWith(Map<String, Object?> me) => AgeConsentRepositoryApi(
      dio: RecordingDio(
        (options, body) => jsonReply(200, <String, Object?>{'id': 'a1', ...me}),
      ).dio,
    ).bodyOwed();

    expect(
      await owedWith(<String, Object?>{
        'age_band': '18_plus',
        'body_chosen': false,
        'body_step_done': false,
      }),
      isTrue,
    );
    // An API from before the skip was recorded says nothing of it.
    expect(
      await owedWith(<String, Object?>{
        'age_band': '18_plus',
        'body_chosen': false,
      }),
      isTrue,
    );
    // Skipped: the body stays unchosen, and the step is not asked again.
    expect(
      await owedWith(<String, Object?>{
        'age_band': '18_plus',
        'body_chosen': false,
        'body_step_done': true,
      }),
      isFalse,
    );
    expect(
      await owedWith(<String, Object?>{
        'age_band': '18_plus',
        'body_chosen': true,
        'body_step_done': true,
      }),
      isFalse,
    );
    expect(
      await owedWith(<String, Object?>{
        'age_band': '13_17',
        'body_chosen': false,
      }),
      isFalse,
    );
  });

  test('a failed read is not taken as no answer', () async {
    final rig = RecordingDio(
      (options, body) => jsonReply(503, <String, Object?>{
        'error': <String, Object?>{'code': 'unavailable', 'message': 'no'},
      }),
    );
    await expectLater(
      AgeConsentRepositoryApi(dio: rig.dio).isDone(),
      throwsA(isA<ApiFailure>()),
    );
  });

  test('a refusal from the API surfaces', () async {
    final rig = RecordingDio(
      (options, body) => jsonReply(409, <String, Object?>{
        'error': <String, Object?>{
          'code': 'age_band_locked',
          'message': 'locked',
          'details': <String, Object?>{},
        },
      }),
    );
    await expectLater(
      AgeConsentRepositoryApi(dio: rig.dio).confirmAdult(),
      throwsA(
        isA<ApiFailure>().having((e) => e.code, 'code', 'age_band_locked'),
      ),
    );
  });

  test(
    'an under-13 answer is sent as under_13 and refused by the engine',
    () async {
      final rig = RecordingDio(
        (options, body) => jsonReply(422, <String, Object?>{
          'error': <String, Object?>{
            'code': 'under_13',
            'message': 'Apparule is for people 13 and over',
          },
        }),
      );
      await expectLater(
        AgeConsentRepositoryApi(dio: rig.dio).declareUnder13(),
        throwsA(isA<ApiFailure>().having((e) => e.code, 'code', 'under_13')),
      );
      expect(rig.requests.single.options.method, 'PUT');
      expect(rig.requests.single.options.path, '/api/v1/me/age-band');
      expect(jsonDecode(rig.requests.single.body), <String, Object?>{
        'band': 'under_13',
      });
    },
  );

  test(
    'a 13 to 17 answer without the parent is refused by the engine',
    () async {
      final rig = RecordingDio(
        (options, body) => jsonReply(422, <String, Object?>{
          'error': <String, Object?>{
            'code': 'parent_consent_required',
            'message': 'A parent or guardian must agree',
          },
        }),
      );
      await expectLater(
        AgeConsentRepositoryApi(
          dio: rig.dio,
        ).requestParentConsent('p@example.com', parentName: 'Ada Parent'),
        throwsA(
          isA<ApiFailure>().having(
            (e) => e.code,
            'code',
            'parent_consent_required',
          ),
        ),
      );
    },
  );

  test('the parent name is read off the approval', () async {
    final status = await AgeConsentRepositoryApi(
      dio: RecordingDio(
        (options, body) => jsonReply(200, <String, Object?>{
          'id': 'a1',
          'age_band': '13_17',
          'parent_consent': <String, Object?>{
            'state': 'pending',
            'parent_email': 'mum@example.com',
            'parent_name': 'Ada Mum',
          },
        }),
      ).dio,
    ).parentConsent();
    expect(status?.parentName, 'Ada Mum');
  });

  test(
    'a new link while the approval is pending is refused as no access',
    () async {
      final rig = RecordingDio(
        (options, body) => jsonReply(403, <String, Object?>{
          'error': <String, Object?>{
            'code': 'forbidden',
            'message': 'A parent or guardian has not approved this account yet',
            'details': <String, Object?>{'reason': 'parent_consent_pending'},
          },
        }),
      );
      await expectLater(
        AgeConsentRepositoryApi(
          dio: rig.dio,
        ).sendParentConsent('d@example.com', parentName: 'Dad Ade'),
        throwsA(
          isA<NoAccessError>().having(
            (e) => e.reason,
            'reason',
            'parent_consent_pending',
          ),
        ),
      );
    },
  );
}
