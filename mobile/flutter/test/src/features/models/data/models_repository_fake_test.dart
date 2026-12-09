import 'package:apparule/src/features/models/data/models_repository_fake.dart';
import 'package:apparule/src/features/models/domain/model_models.dart';
import 'package:flutter_test/flutter_test.dart';

/// The seeded models fake: discovery rules, bookings, tags and portfolio.
void main() {
  final today = DateTime(2026, 12, 9);
  DateTime day(int ahead) => today.add(Duration(days: ahead));

  ModelsRepositoryFake designer({String viewer = 'maisonadaora'}) =>
      ModelsRepositoryFake(viewer: viewer, now: () => today);

  group('discovery', () {
    test('lists models and never an account under 18', () async {
      final list = await designer().models();

      expect(list, isNotEmpty);
      expect(
        list.map((m) => m.person.username),
        isNot(contains('junior.teen')),
      );
    });

    test('a minor has no profile to open', () async {
      await expectLater(designer().model('junior.teen'), throwsStateError);
    });

    test('searches by name and by city', () async {
      final fake = designer();

      expect(
        (await fake.models(query: 'inès')).single.person.username,
        'ines.benali',
      );
      expect(
        (await fake.models(city: 'Lyon')).single.person.username,
        'ines.benali',
      );
      expect(await fake.models(query: 'zzz'), isEmpty);
    });

    test('a model not taking bookings is listed but flagged', () async {
      final list = await designer().models();

      expect(
        list.firstWhere((m) => m.person.username == 'amani.said').bookable,
        isFalse,
      );
    });
  });

  group('profile', () {
    test('carries walks, shoots, height, sizes and the book flag', () async {
      final profile = await designer().model('ines.benali');

      expect(
        profile.walksCount + profile.shootsCount,
        profile.portfolio.length,
      );
      expect(profile.walksCount, 2);
      expect(profile.shootsCount, 2);
      expect(profile.heightCm, 178);
      expect(profile.sizes.bustCm, 84);
      expect(profile.myBookingOpen, isTrue);
      expect(profile.taggedPostsCount, 1);
    });

    test('a shopper cannot book and a not-booking model is closed', () async {
      final shopper = ModelsRepositoryFake(canBook: () => false);

      expect((await shopper.model('ines.benali')).myBookingOpen, isFalse);
      expect((await designer().model('amani.said')).myBookingOpen, isFalse);
    });

    test('the own profile saves and the portfolio adds and removes', () async {
      final fake = designer(viewer: 'chinedu.ok');

      await fake.saveMyProfile(
        const MyModelProfile(headline: 'Street', heightCm: 180),
      );
      final item = await fake.addPortfolioItem(
        kind: PortfolioKind.shoot,
        title: 'Autumn',
        occurredOn: DateTime(2026, 10),
      );

      var mine = await fake.myProfile();
      expect(mine.headline, 'Street');
      expect(mine.portfolio.single.title, 'Autumn');

      await fake.removePortfolioItem(item.id);
      mine = await fake.myProfile();
      expect(mine.portfolio, isEmpty);
      expect(mine.headline, 'Street');
    });
  });

  group('bookings', () {
    test('a request lands pending on both sides', () async {
      final fake = designer();

      final booking = await fake.requestBooking(
        'fatou.ndiaye',
        BookingRequest(startsOn: day(3), endsOn: day(4), note: 'Show'),
      );

      expect(booking.state, BookingState.pending);
      expect(
        (await fake.bookings(BookingSide.requester)).map((b) => b.id),
        contains(booking.id),
      );
      expect(await fake.bookings(BookingSide.model), isEmpty);
    });

    test('an accepted booking over those days is date_taken', () async {
      final fake = designer();

      await expectLater(
        fake.requestBooking(
          'ines.benali',
          BookingRequest(startsOn: day(20), endsOn: day(21)),
        ),
        throwsA(isA<DateTakenError>()),
      );
      await expectLater(
        fake.requestBooking(
          'ines.benali',
          BookingRequest(startsOn: day(21)),
        ),
        throwsA(isA<DateTakenError>()),
      );
      final free = await fake.requestBooking(
        'ines.benali',
        BookingRequest(startsOn: day(22)),
      );
      expect(free.state, BookingState.pending);
    });

    test('past days, a minor and a closed model are refused', () async {
      final fake = designer();

      await expectLater(
        fake.requestBooking('fatou.ndiaye', BookingRequest(startsOn: day(-2))),
        throwsStateError,
      );
      await expectLater(
        fake.requestBooking('junior.teen', BookingRequest(startsOn: day(3))),
        throwsStateError,
      );
      await expectLater(
        fake.requestBooking('amani.said', BookingRequest(startsOn: day(3))),
        throwsStateError,
      );
    });

    test('a requester that may not book is refused', () async {
      final shopper = ModelsRepositoryFake(
        canBook: () => false,
        now: () => today,
      );

      await expectLater(
        shopper.requestBooking(
          'fatou.ndiaye',
          BookingRequest(startsOn: day(3)),
        ),
        throwsStateError,
      );
    });

    test('the same days twice from one requester are refused', () async {
      final fake = designer();
      await fake.requestBooking(
        'fatou.ndiaye',
        BookingRequest(startsOn: day(3)),
      );

      await expectLater(
        fake.requestBooking('fatou.ndiaye', BookingRequest(startsOn: day(3))),
        throwsStateError,
      );
    });

    test('the model accepts, declines and cancels; accept re-checks', () async {
      final fake = designer(viewer: 'ines.benali');
      final pending = await fake.bookings(
        BookingSide.model,
        state: BookingState.pending,
      );
      expect(pending, hasLength(3));

      // Overlaps the accepted booking.
      await expectLater(
        fake.accept('booking-seed-2'),
        throwsA(isA<DateTakenError>()),
      );
      final accepted = await fake.accept('booking-seed-3');
      expect(accepted.state, BookingState.accepted);
      final declined = await fake.decline('booking-seed-4');
      expect(declined.state, BookingState.declined);
      // Only pending requests can be accepted or declined.
      await expectLater(fake.accept('booking-seed-4'), throwsStateError);
      await expectLater(fake.decline('booking-seed-3'), throwsStateError);
      final cancelled = await fake.cancel('booking-seed-3');
      expect(cancelled.state, BookingState.cancelled);
      await expectLater(fake.cancel('booking-seed-3'), throwsStateError);
    });

    test('a requester cannot accept or decline', () async {
      final fake = designer();

      await expectLater(fake.accept('booking-seed-3'), throwsStateError);
      await expectLater(fake.decline('booking-seed-3'), throwsStateError);
      expect(
        await fake.bookings(BookingSide.requester),
        hasLength(3),
      );
    });

    test('the requester cancels a pending request', () async {
      final fake = designer();
      final booking = await fake.requestBooking(
        'fatou.ndiaye',
        BookingRequest(startsOn: day(8)),
      );

      final cancelled = await fake.cancel(booking.id);

      expect(cancelled.state, BookingState.cancelled);
      expect(
        (await fake.bookings(
          BookingSide.requester,
          state: BookingState.pending,
        )).map((b) => b.id),
        isNot(contains(booking.id)),
      );
    });
  });

  group('tags', () {
    test('replaces the set and answers the models', () async {
      final fake = designer();

      final tagged = await fake.setPostModelTags('post-x', <String>[
        'ines.benali',
        'aicha.kone',
      ]);

      expect(tagged.map((m) => m.username), <String>[
        'ines.benali',
        'aicha.kone',
      ]);
      expect(
        (await fake.taggedLooks('aicha.kone')).map((l) => l.id),
        contains('post-x'),
      );
      await fake.setPostModelTags('post-x', <String>['ines.benali']);
      expect(await fake.taggedLooks('aicha.kone'), isEmpty);
    });

    test('more than five is refused', () async {
      final fake = designer();

      await expectLater(
        fake.setPostModelTags('post-x', <String>[
          'ines.benali',
          'aicha.kone',
          'marcus.bellamy',
          'amani.said',
          'fatou.ndiaye',
          'ibi.briggs',
        ]),
        throwsA(
          isA<ModelTagError>().having((e) => e.code, 'code', 'too_many'),
        ),
      );
      final five = await fake.setPostModelTags('post-x', <String>[
        'ines.benali',
        'aicha.kone',
        'marcus.bellamy',
        'amani.said',
        'fatou.ndiaye',
      ]);
      expect(five, hasLength(maxModelTags));
    });

    test('a minor and an account with no model role are refused', () async {
      final fake = designer();

      await expectLater(
        fake.setPostModelTags('post-x', <String>['junior.teen']),
        throwsA(isA<ModelTagError>().having((e) => e.code, 'code', 'minor')),
      );
      await expectLater(
        fake.setPostModelTags('post-x', <String>['temi.adeyemi']),
        throwsA(
          isA<ModelTagError>().having((e) => e.code, 'code', 'not_model'),
        ),
      );
    });

    test('a tagged model removes only their own tag', () async {
      final fake = designer(viewer: 'ines.benali');

      expect(fake.tagsOf('post-adaora-ivory-mermaid'), hasLength(1));
      await fake.removeMyTag('post-adaora-ivory-mermaid');

      expect(fake.tagsOf('post-adaora-ivory-mermaid'), isEmpty);
    });
  });
}
