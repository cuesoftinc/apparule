import 'dart:convert';
import 'dart:io';

import 'package:apparule/src/core/data/api_errors.dart';
import 'package:apparule/src/features/profile/data/profile_repository_api.dart';
import 'package:apparule/src/features/profile/domain/profile.dart';
import 'package:apparule/src/features/reels/data/media_upload.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../../helpers/recording_dio.dart';

const Map<String, Object?> _account = <String, Object?>{
  'id': 'acct-1',
  'email': 'temi.adeyemi@example.com',
  'username': 'temi.adeyemi',
  'display_name': 'Temitope Adeyemi',
  'avatar_url': null,
  'bio': 'Lagos girl who lives in ankara and lace.',
  'profile_location': <String, String>{
    'city': 'Lagos',
    'state': 'Lagos',
    'country': 'NG',
  },
  'deletion_state': 'active',
  'measurement_template': 'women',
  'notification_prefs': <String, bool>{
    'quotes': true,
    'order_status': false,
    'social': true,
    'payouts': true,
    'new_requests': true,
    'new_followers': false,
    'fresh_outfits': true,
    'freshness_reminders': false,
    'email_digest': true,
  },
  'privacy_prefs': <String, bool>{
    'nearby_recommendations': false,
  },
  'consent': <Map<String, String>>[
    <String, String>{
      'document': 'terms',
      'version': '2026-07',
      'accepted_at': '2026-07-01T10:00:00Z',
    },
  ],
};

void main() {
  test('me maps the account onto the profile', () async {
    final rig = RecordingDio((options, body) => jsonReply(200, _account));
    final profile = await ProfileRepositoryApi(dio: rig.dio).me();

    expect(rig.requests.single.options.path, '/api/v1/me');
    expect(profile?.username, 'temi.adeyemi');
    expect(profile?.location?.city, 'Lagos');
    expect(profile?.measurementTemplate, MeasurementTemplate.women);
    expect(profile?.consent.single.document, 'terms');
    expect(profile?.deletionPending, isFalse);
    // quotes on, order_status off: the combined switch reads off.
    expect(profile?.notificationPrefs.quotesOrderStatus, isFalse);
    // The other switches and the privacy switches come from the account.
    expect(profile?.notificationPrefs.newFollowers, isFalse);
    expect(profile?.notificationPrefs.freshnessReminders, isFalse);
    expect(profile?.notificationPrefs.emailDigest, isTrue);
    expect(profile?.privacyPrefs.nearbyRecommendations, isFalse);
    expect(profile?.isTeen, isFalse);
  });

  test(
    "the consent ledger is the account's own, in the order the API gives",
    () async {
      final rig = RecordingDio(
        (options, body) => jsonReply(200, <String, Object?>{
          ..._account,
          'consent': <Map<String, String>>[
            <String, String>{
              'document': 'tos',
              'version': '1',
              'accepted_at': '2026-12-01T09:30:00Z',
            },
            <String, String>{
              'document': 'privacy',
              'version': '1',
              'accepted_at': '2026-12-01T09:30:01Z',
            },
          ],
        }),
      );
      final profile = await ProfileRepositoryApi(dio: rig.dio).me();

      expect(profile?.consent.map((record) => record.document), <String>[
        'tos',
        'privacy',
      ]);
      expect(profile?.consent.first.version, '1');
      expect(
        profile?.consent.last.acceptedAt,
        DateTime.utc(2026, 12, 1, 9, 30, 1),
      );
    },
  );

  test('an account with no consent lines reads an empty ledger', () async {
    final rig = RecordingDio(
      (options, body) => jsonReply(200, <String, Object?>{
        for (final entry in _account.entries)
          if (entry.key != 'consent') entry.key: entry.value,
      }),
    );

    expect((await ProfileRepositoryApi(dio: rig.dio).me())?.consent, isEmpty);
  });

  test('me maps sign_in_method onto how the account signs in', () async {
    Future<SignInMethod?> methodFor(Object? wire) async {
      final rig = RecordingDio(
        (options, body) => jsonReply(200, <String, Object?>{
          ..._account,
          'sign_in_method': ?wire,
        }),
      );
      return (await ProfileRepositoryApi(dio: rig.dio).me())?.signInMethod;
    }

    expect(await methodFor('email'), SignInMethod.emailCode);
    expect(await methodFor('google'), SignInMethod.google);
    expect(await methodFor('apple'), SignInMethod.apple);
    // An API that does not say never reads as Google.
    expect(await methodFor(null), isNull);
    expect(await methodFor('passkey'), isNull);
  });

  test('a signed-out session reads as no profile', () async {
    final rig = RecordingDio(
      (options, body) => jsonReply(401, <String, String>{'code': 'unauth'}),
    );

    expect(await ProfileRepositoryApi(dio: rig.dio).me(), isNull);
  });

  test('updateMe patches the display name, bio and location', () async {
    final rig = RecordingDio((options, body) => jsonReply(200, _account));
    final repository = ProfileRepositoryApi(dio: rig.dio);

    final profile = await repository.updateMe(
      displayName: 'Temitope A.',
      bio: 'bridal',
      location: const ProfileLocation(
        city: 'Abuja',
        state: 'FCT',
        country: 'NG',
      ),
    );

    final request = rig.requests.single;
    expect(request.options.method, 'PATCH');
    expect(jsonDecode(request.body), <String, Object?>{
      'display_name': 'Temitope A.',
      'bio': 'bridal',
      'profile_location': <String, String>{
        'city': 'Abuja',
        'state': 'FCT',
        'country': 'NG',
      },
    });
    expect(profile.bio, 'Lagos girl who lives in ankara and lace.');
  });

  test('clearing the location sends null', () async {
    final rig = RecordingDio((options, body) => jsonReply(200, _account));
    await ProfileRepositoryApi(dio: rig.dio).updateMe(clearLocation: true);

    expect(jsonDecode(rig.requests.single.body), <String, Object?>{
      'profile_location': null,
    });
  });

  test('the language goes to PATCH /me/language and a signed-out call is '
      'ignored', () async {
    final rig = RecordingDio((options, body) => jsonReply(200, _account));
    await ProfileRepositoryApi(dio: rig.dio).setLanguage('fr');

    final request = rig.requests.single;
    expect(request.options.method, 'PATCH');
    expect(request.options.path, '/api/v1/me/language');
    expect(jsonDecode(request.body), <String, Object?>{'language': 'fr'});

    final signedOut = RecordingDio(
      (options, body) => jsonReply(401, <String, Object?>{
        'error': <String, Object?>{'code': 'unauthenticated'},
      }),
    );
    await ProfileRepositoryApi(dio: signedOut.dio).setLanguage('ar');
    expect(signedOut.requests, hasLength(1));

    final refused = RecordingDio(
      (options, body) => jsonReply(422, <String, Object?>{
        'error': <String, Object?>{'code': 'validation_failed'},
      }),
    );
    await expectLater(
      ProfileRepositoryApi(dio: refused.dio).setLanguage('de'),
      throwsA(isA<DioException>()),
    );
  });

  test('skipping the body step records the skip and chooses no '
      'body', () async {
    final rig = RecordingDio((options, body) => jsonReply(200, _account));

    await ProfileRepositoryApi(dio: rig.dio).skipBodyStep();

    expect(rig.requests.single.options.method, 'PATCH');
    expect(jsonDecode(rig.requests.single.body), <String, Object?>{
      'body_step_skipped': true,
    });
  });

  test('the body choice is read from the account and goes through '
      'PATCH', () async {
    final rig = RecordingDio(
      (options, body) => jsonReply(200, <String, Object?>{
        ..._account,
        'body_choice': 'men',
      }),
    );
    final repository = ProfileRepositoryApi(dio: rig.dio);

    final saved = await repository.setBodyChoice(BodyChoice.men);

    expect(jsonDecode(rig.requests.single.body), <String, Object?>{
      'body_choice': 'men',
    });
    expect(saved.bodyChoice, BodyChoice.men);
    expect(BodyChoice.fromWire('women'), BodyChoice.women);
    // An account the API says nothing of, or a value it does not know, is
    // Unisex.
    expect(BodyChoice.fromWire(null), BodyChoice.neutral);
    expect(BodyChoice.fromWire('other'), BodyChoice.neutral);
    final plain = RecordingDio((options, body) => jsonReply(200, _account));
    expect(
      (await ProfileRepositoryApi(dio: plain.dio).me())?.bodyChoice,
      BodyChoice.neutral,
    );
  });

  test('the template and the notification flags go through PATCH', () async {
    final rig = RecordingDio((options, body) => jsonReply(200, _account));
    final repository = ProfileRepositoryApi(dio: rig.dio);

    await repository.setMeasurementTemplate(MeasurementTemplate.men);
    await repository.setNotificationPrefs(
      const NotificationPrefs(likesComments: false),
    );

    expect(jsonDecode(rig.requests[0].body), <String, Object?>{
      'measurement_template': 'men',
    });
    expect(jsonDecode(rig.requests[1].body), <String, Object?>{
      'notification_prefs': <String, bool>{
        'quotes': true,
        'order_status': true,
        'social': false,
        'payouts': true,
        'new_requests': true,
        'new_followers': false,
        'fresh_outfits': true,
        'freshness_reminders': true,
        'email_digest': false,
      },
    });
  });

  test('every switch is saved on the account, none in memory', () async {
    final rig = RecordingDio((options, body) => jsonReply(200, _account));
    final repository = ProfileRepositoryApi(dio: rig.dio);

    await repository.setNotificationPrefs(
      const NotificationPrefs(newRequests: false, emailDigest: true),
    );
    await repository.setPrivacyPrefs(const PrivacyPrefs());

    final notifications =
        (jsonDecode(rig.requests[0].body)
                as Map<String, Object?>)['notification_prefs']!
            as Map<String, Object?>;
    expect(notifications['new_requests'], isFalse);
    expect(notifications['email_digest'], isTrue);
    expect(jsonDecode(rig.requests[1].body), <String, Object?>{
      'privacy_prefs': <String, bool>{
        'nearby_recommendations': true,
        'model_training': false,
        'share_links': false,
        'appear_on_guest_lists': true,
      },
    });
    // A fresh repository reads the saved values back from the account.
    final again = await ProfileRepositoryApi(dio: rig.dio).me();
    expect(again?.notificationPrefs.emailDigest, isTrue);
    expect(again?.privacyPrefs.nearbyRecommendations, isFalse);
    // Model training is off until the API says it was granted.
    expect(again?.privacyPrefs.modelTraining, isFalse);
  });

  test(
    'model_training is read from privacy_prefs and sent when switched',
    () async {
      final rig = RecordingDio(
        (options, body) => jsonReply(200, <String, Object?>{
          ..._account,
          'privacy_prefs': <String, bool>{
            'nearby_recommendations': true,
            'model_training': true,
          },
        }),
      );
      final repository = ProfileRepositoryApi(dio: rig.dio);
      await repository.setPrivacyPrefs(const PrivacyPrefs(modelTraining: true));
      expect(
        (jsonDecode(rig.requests[0].body)
            as Map<String, Object?>)['privacy_prefs'],
        containsPair('model_training', true),
      );
      expect((await repository.me())?.privacyPrefs.modelTraining, isTrue);
    },
  );

  test('deletion and export hit their endpoints', () async {
    final rig = RecordingDio((options, body) {
      if (options.path.endsWith('/export')) {
        return jsonReply(200, <String, Object?>{'account': _account});
      }
      return jsonReply(200, <String, Object?>{
        ..._account,
        'deletion_state': 'deletion_pending',
      });
    });
    final repository = ProfileRepositoryApi(dio: rig.dio);

    final profile = await repository.requestDeletion();
    final export = await repository.exportData();

    expect(rig.requests[0].options.path, '/api/v1/me/deletion');
    expect(rig.requests[0].options.method, 'POST');
    expect(profile.deletionPending, isTrue);
    expect(rig.requests[1].options.path, '/api/v1/me/export');
    expect(export.keys, contains('account'));
  });

  group('the profile photo', () {
    const signed = 'https://media.example.com/avatars/m-9.jpg?sig=abc';

    File photo() {
      final file = File('${Directory.systemTemp.path}/avatar_repo_test.jpg')
        ..writeAsStringSync('square-jpeg-bytes');
      addTearDown(file.deleteSync);
      return file;
    }

    test('setAvatar uploads an avatar ticket, then patches its media id, '
        'and the account comes back with the signed url', () async {
      final rig = RecordingDio((o, body) {
        if (o.path == '/api/v1/media/tickets') {
          return jsonReply(201, <String, Object?>{
            'id': 'b1',
            'upload': <String, Object?>{
              'ticket': 'v1.t',
              'url': 'https://u.example.com/x',
            },
          });
        }
        if (o.path == '/api/v1/media/batches/b1') {
          return jsonReply(200, <String, Object?>{
            'status': 'ready',
            'items': <Object?>[
              <String, Object?>{'id': 'media-9'},
            ],
          });
        }
        return jsonReply(200, <String, Object?>{
          ..._account,
          'avatar_url': signed,
        });
      });
      final uploads = RecordingDio(
        (o, b) => jsonReply(202, <String, Object?>{}),
      );
      final repository = ProfileRepositoryApi(
        dio: rig.dio,
        uploader: MediaUploader(
          rig.dio,
          pollEvery: Duration.zero,
          uploadDio: uploads.dio,
        ),
      );
      final shares = <double>[];

      final profile = await repository.setAvatar(
        UploadSource(photo().path),
        onProgress: shares.add,
      );

      final ticket = rig.requests.firstWhere(
        (r) => r.options.path == '/api/v1/media/tickets',
      );
      expect(jsonDecode(ticket.body), <String, Object?>{
        'kind': 'avatar',
        'count': 1,
      });
      expect(uploads.requests.single.options.headers['Upload-Ticket'], 'v1.t');
      final patch = rig.requests.last;
      expect(patch.options.method, 'PATCH');
      expect(patch.options.path, '/api/v1/me');
      expect(jsonDecode(patch.body), <String, Object?>{
        'avatar_media_id': 'media-9',
      });
      expect(profile.avatarUrl, signed);
    });

    test('removeAvatar patches a null media id', () async {
      final rig = RecordingDio((o, body) => jsonReply(200, _account));

      final profile = await ProfileRepositoryApi(dio: rig.dio).removeAvatar();

      expect(rig.requests.single.options.method, 'PATCH');
      expect(jsonDecode(rig.requests.single.body), <String, Object?>{
        'avatar_media_id': null,
      });
      expect(profile.avatarUrl, isNull);
    });

    test('a 422 from the account keeps its readable message', () async {
      final rig = RecordingDio(
        (o, body) => jsonReply(422, <String, Object?>{
          'error': <String, Object?>{
            'code': 'validation_failed',
            'message': 'The photo must be square.',
          },
        }),
      );

      await expectLater(
        ProfileRepositoryApi(dio: rig.dio).removeAvatar(),
        throwsA(
          isA<ApiFailure>()
              .having((e) => e.status, 'status', 422)
              .having((e) => e.code, 'code', 'validation_failed')
              .having((e) => e.message, 'message', 'The photo must be square.'),
        ),
      );
    });
  });

  test('privacy_prefs carries the four privacy switches, and a 13 to 17 '
      'account reads as a teen', () async {
    final rig = RecordingDio(
      (options, body) => jsonReply(200, <String, Object?>{
        ..._account,
        'age_band': '13_17',
      }),
    );
    final repository = ProfileRepositoryApi(dio: rig.dio);
    expect((await repository.me())?.isTeen, isTrue);

    await repository.setPrivacyPrefs(const PrivacyPrefs(modelTraining: true));
    final sent =
        (jsonDecode(rig.requests.last.body)
                as Map<String, Object?>)['privacy_prefs']!
            as Map<String, Object?>;
    expect(sent.keys.toSet(), <String>{
      'nearby_recommendations',
      'model_training',
      'share_links',
      'appear_on_guest_lists',
    });
  });
}
