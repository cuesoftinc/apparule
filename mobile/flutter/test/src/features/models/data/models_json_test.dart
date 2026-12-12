import 'package:apparule/src/core/data/api_errors.dart';
import 'package:apparule/src/features/feed/data/post_repository_api.dart';
import 'package:apparule/src/features/models/data/model_json.dart';
import 'package:apparule/src/features/models/data/models_repository_api.dart';
import 'package:apparule/src/features/models/domain/model_models.dart';
import 'package:apparule/src/features/profile/data/roles_repository_api.dart';
import 'package:apparule/src/features/reels/data/media_upload.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../../helpers/recording_dio.dart';

Map<String, Object?> person(String name) => <String, Object?>{
  'id': 'acc-$name',
  'username': name,
  'display_name': name.toUpperCase(),
  'avatar_url': null,
  'is_designer': false,
};

class _RecordingUploader extends MediaUploader {
  // ignore: use_super_parameters, the base field is private.
  _RecordingUploader(Dio dio) : super(dio);

  final List<String> kinds = <String>[];

  @override
  Future<String> upload(
    UploadSource source, {
    required String kind,
    void Function(double fraction)? onProgress,
    void Function()? onSafetyCheckStarting,
    void Function()? onChecking,
    ClipChoices? choices,
  }) async {
    kinds.add(kind);
    return 'media-1';
  }
}

void main() {
  test('a model profile parses sizes, portfolio and counts', () {
    final profile = modelProfileFromJson(<String, dynamic>{
      'person': person('ines'),
      'headline': 'Runway',
      'bio': 'Lyon',
      'height_cm': 178,
      'sizes': <String, Object?>{'bust_cm': 84, 'dress': 'UK 8'},
      'city': 'Lyon',
      'bookable': false,
      'walks_count': 3,
      'shoots_count': 1,
      'portfolio': <Object?>[
        <String, Object?>{
          'id': 'p1',
          'kind': 'shoot',
          'title': 'Autumn',
          'occurred_on': '2026-10-02',
          'media_url': '/social/looks/x.jpg',
        },
      ],
      'tagged_posts_count': 4,
      'my_booking_open': true,
    });

    expect(profile.person.username, 'ines');
    expect(profile.heightCm, 178);
    expect(profile.sizes.bustCm, 84);
    expect(profile.sizes.dress, 'UK 8');
    expect(profile.bookable, isFalse);
    expect(profile.walksCount, 3);
    expect(profile.portfolio.single.kind, PortfolioKind.shoot);
    expect(profile.portfolio.single.occurredOn, DateTime(2026, 10, 2));
    expect(profile.taggedPostsCount, 4);
    expect(profile.myBookingOpen, isTrue);
  });

  test('a booking parses its two people, event and offer', () {
    final booking = bookingFromJson(<String, dynamic>{
      'id': 'b1',
      'state': 'accepted',
      'starts_on': '2027-01-10',
      'ends_on': '2027-01-12',
      'note': 'Show',
      'rate_offer_minor': 50000,
      'currency': 'USD',
      'model': person('ines'),
      'requester': person('maison'),
      'event': <String, Object?>{'id': 'e1', 'title': 'Gala'},
    });

    expect(booking.state, BookingState.accepted);
    expect(booking.endsOn, DateTime(2027, 1, 12));
    expect(booking.rateOfferMinor, 50000);
    expect(booking.eventTitle, 'Gala');
    expect(booking.requester.username, 'maison');
  });

  test('a post carries its model tags and none by default', () {
    Map<String, dynamic> post(List<Object?>? tags) => <String, dynamic>{
      'id': 'p1',
      'designer': person('maison'),
      'caption': 'x',
      'created_at': '2026-12-01T10:00:00Z',
      'model_tags': ?tags,
    };

    expect(PostRepositoryApi.postFromJson(post(null)).modelTags, isEmpty);
    final tagged = PostRepositoryApi.postFromJson(
      post(<Object?>[person('ines')]),
    );
    expect(tagged.modelTags.single.username, 'ines');
  });

  test('roles read from /me', () {
    expect(
      rolesFromJson(<String, dynamic>{
        'roles': <String>['model'],
      }),
      <String>{'model'},
    );
  });

  group('API repository', () {
    ModelsRepositoryApi api(
      RecordingDio recorder,
    ) => ModelsRepositoryApi(dio: recorder.dio);

    test('lists models with the city and query', () async {
      final recorder = RecordingDio(
        (options, body) => jsonReply(200, <String, Object?>{
          'items': <Object?>[
            <String, Object?>{
              'person': person('ines'),
              'headline': 'Runway',
              'bookable': true,
            },
          ],
          'next_cursor': null,
        }),
      );

      final list = await api(recorder).models(city: 'Lyon', query: 'in');

      expect(list.single.person.username, 'ines');
      final request = recorder.requests.single.options;
      expect(request.path, '/api/v1/models');
      expect(request.queryParameters['city'], 'Lyon');
      expect(request.queryParameters['q'], 'in');
    });

    test('a booking posts its days and an idempotency key', () async {
      final recorder = RecordingDio(
        (options, body) => jsonReply(201, <String, Object?>{
          'id': 'b1',
          'state': 'pending',
          'starts_on': '2027-01-10',
          'ends_on': '2027-01-10',
          'model': person('ines'),
          'requester': person('maison'),
        }),
      );

      final booking = await api(recorder).requestBooking(
        'ines',
        BookingRequest(
          startsOn: DateTime(2027, 1, 10),
          note: 'Show',
          rateOfferMinor: 1000,
          currency: 'USD',
        ),
      );

      expect(booking.state, BookingState.pending);
      final request = recorder.requests.single;
      expect(request.options.path, '/api/v1/models/ines/bookings');
      expect(request.options.headers['Idempotency-Key'], isNotNull);
      expect(request.body, contains('"starts_on":"2027-01-10"'));
      expect(request.body, contains('"rate_offer_minor":1000'));
    });

    test('409 date_taken becomes DateTakenError', () async {
      final recorder = RecordingDio(
        (options, body) => jsonReply(409, <String, Object?>{
          'error': <String, Object?>{'code': 'date_taken', 'message': 'no'},
        }),
      );

      await expectLater(
        api(recorder).requestBooking(
          'ines',
          BookingRequest(startsOn: DateTime(2027, 1, 10)),
        ),
        throwsA(isA<DateTakenError>()),
      );
      await expectLater(
        api(recorder).accept('b1'),
        throwsA(isA<DateTakenError>()),
      );
    });

    test('bookings ask for a side and actions post to the booking', () async {
      final recorder = RecordingDio((options, body) {
        if (options.method == 'GET') {
          return jsonReply(200, <String, Object?>{'items': <Object?>[]});
        }
        return jsonReply(200, <String, Object?>{
          'id': 'b1',
          'state': 'declined',
          'starts_on': '2027-01-10',
          'model': person('ines'),
          'requester': person('maison'),
        });
      });

      expect(
        (await api(recorder).bookingsPage(BookingSide.model)).items,
        isEmpty,
      );
      final declined = await api(recorder).decline('b1');

      expect(declined.state, BookingState.declined);
      expect(recorder.requests.first.options.queryParameters['as'], 'model');
      expect(
        recorder.requests.last.options.path,
        '/api/v1/bookings/b1/decline',
      );
    });

    test('tags put the usernames and a refusal is a ModelTagError', () async {
      var refuse = false;
      final recorder = RecordingDio((options, body) {
        if (refuse) {
          return jsonReply(409, <String, Object?>{
            'error': <String, Object?>{'code': 'too_many', 'message': 'max'},
          });
        }
        return jsonReply(200, <String, Object?>{
          'model_tags': <Object?>[person('ines')],
        });
      });

      final tags = await api(recorder).setPostModelTags('p1', <String>['ines']);
      expect(tags.single.username, 'ines');
      expect(
        recorder.requests.single.options.path,
        '/api/v1/posts/p1/model-tags',
      );
      expect(recorder.requests.single.body, contains('"usernames":["ines"]'));

      refuse = true;
      await expectLater(
        api(recorder).setPostModelTags('p1', <String>['a']),
        throwsA(isA<ModelTagError>()),
      );
    });

    test(
      'a portfolio picture from the device uploads as an event cover',
      () async {
        final recorder = RecordingDio(
          (options, body) => jsonReply(201, <String, Object?>{
            'id': 'p1',
            'kind': 'walk',
            'title': 'Gala',
            'occurred_on': '2026-10-02',
            'media_id': 'media-1',
          }),
        );
        final uploader = _RecordingUploader(recorder.dio);
        final repo = ModelsRepositoryApi(dio: recorder.dio, uploader: uploader);

        await repo.addPortfolioItem(
          kind: PortfolioKind.walk,
          title: 'Gala',
          occurredOn: DateTime(2026, 10, 2),
          mediaUrl: '/data/user/0/photo.jpg',
        );
        await repo.addPortfolioItem(
          kind: PortfolioKind.walk,
          title: 'Seed',
          occurredOn: DateTime(2026, 10, 2),
          mediaUrl: '/social/looks/x.jpg',
        );

        expect(uploader.kinds, <String>['event_cover']);
        expect(recorder.requests.first.body, contains('"media_id":"media-1"'));
        expect(recorder.requests.last.body, isNot(contains('media_id')));
        expect(recorder.requests.last.body, contains('/social/looks/x.jpg'));
      },
    );

    test('removing my tag deletes /model-tags/me', () async {
      final recorder = RecordingDio((options, body) => jsonReply(204, ''));

      await api(recorder).removeMyTag('p1');

      expect(recorder.requests.single.options.method, 'DELETE');
      expect(
        recorder.requests.single.options.path,
        '/api/v1/posts/p1/model-tags/me',
      );
    });

    test('a 403 on the profile is a no-access error', () async {
      final recorder = RecordingDio(
        (options, body) => jsonReply(403, <String, Object?>{
          'error': <String, Object?>{'code': 'forbidden', 'message': 'no'},
        }),
      );

      await expectLater(
        api(recorder).myProfile(),
        throwsA(isA<NoAccessError>()),
      );
    });
  });
}
