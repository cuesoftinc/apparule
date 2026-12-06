import 'dart:convert';

import 'package:apparule/src/core/data/api_errors.dart';
import 'package:apparule/src/features/auth/data/age_consent_repository_api.dart';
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

  test('a 13 to 17 answer sends the parent consent and no address', () async {
    final rig = RecordingDio(
      (options, body) => jsonReply(200, <String, Object?>{}),
    );
    await AgeConsentRepositoryApi(
      dio: rig.dio,
    ).requestParentConsent('parent@example.com');

    expect(jsonDecode(rig.requests.single.body), <String, Object?>{
      'band': '13_17',
      'parent_consent': true,
    });
    expect(rig.requests.single.body, isNot(contains('parent@example.com')));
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

  test('signed out reads as not done', () async {
    final rig = RecordingDio(
      (options, body) => jsonReply(401, <String, Object?>{
        'error': <String, Object?>{'code': 'unauthorized', 'message': 'no'},
      }),
    );
    expect(await AgeConsentRepositoryApi(dio: rig.dio).isDone(), isFalse);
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
}
