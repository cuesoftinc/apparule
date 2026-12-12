import 'package:apparule/src/core/data/fail_next_seam.dart';
import 'package:apparule/src/core/paging/paged_state.dart';
import 'package:apparule/src/core/sample/sample_media.dart';
import 'package:apparule/src/features/models/data/models_repository.dart';
import 'package:apparule/src/features/models/domain/model_models.dart';

class _Seed {
  const _Seed(
    this.username,
    this.name,
    this.headline,
    this.city,
    this.height, {
    this.minor = false,
    this.bookable = true,
    this.sizes = const ModelSizes(),
    this.look,
  });

  final String username;
  final String name;
  final String headline;
  final String city;
  final int height;
  final bool minor;
  final bool bookable;
  final ModelSizes sizes;
  final String? look;
}

const List<_Seed> _seeds = <_Seed>[
  _Seed(
    'ines.benali',
    'Inès Benali',
    'Runway and editorial',
    'Lyon',
    178,
    sizes: ModelSizes(
      bustCm: 84,
      waistCm: 62,
      hipCm: 90,
      shoeEu: 40,
      dress: 'UK 8',
    ),
    look: 'adaora-ivory-mermaid',
  ),
  _Seed(
    'aicha.kone',
    'Aïcha Koné',
    'Bridal and lookbook',
    'Abidjan',
    174,
    sizes: ModelSizes(bustCm: 86, waistCm: 64, hipCm: 92, shoeEu: 39),
    look: 'ifeoma-lace-gown',
  ),
  _Seed(
    'marcus.bellamy',
    'Marcus Bellamy',
    'Menswear and streetwear',
    'New York',
    188,
    sizes: ModelSizes(waistCm: 80, shoeEu: 44, dress: 'Suit 40'),
    look: 'ytc-varsity',
  ),
  _Seed(
    'amani.said',
    'Amani Said',
    'Resortwear and swimwear',
    'Mombasa',
    176,
    bookable: false,
    look: 'aisha-linen-kaftan',
  ),
  _Seed(
    'fatou.ndiaye',
    'Fatou Ndiaye',
    'Runway',
    'Dakar',
    180,
    look: 'iyabo-agbada-royal',
  ),
  _Seed(
    'ibi.briggs',
    'Ibinabo Briggs',
    'Editorial',
    'Port Harcourt',
    172,
    look: 'ifeoma-red-gown',
  ),
  _Seed(
    'junior.teen',
    'Junior Teen',
    'Student model',
    'Lagos',
    170,
    minor: true,
  ),
];

/// In-memory models for dev and tests: seeded sample models (one is a minor
/// and never listed or bookable), real booking, tagging and portfolio
/// mutations.
class ModelsRepositoryFake with FailNextSeam implements ModelsRepository {
  ModelsRepositoryFake({
    this.viewer = 'temi.adeyemi',
    this.viewerName = 'Temitope Adeyemi',
    bool Function()? canBook,
    DateTime Function()? now,
  }) : _canBook = canBook ?? (() => true),
       _now = now ?? DateTime.now {
    final start = _day(_now()).add(const Duration(days: 20));
    _bookings.add(
      ModelBooking(
        id: 'booking-seed-1',
        state: BookingState.accepted,
        startsOn: start,
        endsOn: start.add(const Duration(days: 1)),
        model: _ref('ines.benali'),
        requester: _ref('maisonadaora'),
        note: 'Autumn lookbook',
      ),
    );
    for (final (id, from, requester) in <(String, int, String)>[
      ('booking-seed-2', 20, 'marcus.bellamy'),
      ('booking-seed-3', 30, 'maisonadaora'),
      ('booking-seed-4', 35, 'maisonadaora'),
    ]) {
      final first = _day(_now()).add(Duration(days: from));
      _bookings.add(
        ModelBooking(
          id: id,
          state: BookingState.pending,
          startsOn: first,
          endsOn: first.add(const Duration(days: 1)),
          model: _ref('ines.benali'),
          requester: _ref(requester),
        ),
      );
    }
    _posts['post-adaora-ivory-mermaid'] = <String>['ines.benali'];
  }

  final String viewer;
  final String viewerName;
  final bool Function() _canBook;
  final DateTime Function() _now;

  final Map<String, MyModelProfile> _own = <String, MyModelProfile>{};
  final List<ModelBooking> _bookings = <ModelBooking>[];
  final Map<String, List<String>> _posts = <String, List<String>>{};
  int _sequence = 0;

  static DateTime _day(DateTime value) =>
      DateTime(value.year, value.month, value.day);

  _Seed? _seed(String username) {
    for (final seed in _seeds) {
      if (seed.username == username) return seed;
    }
    return null;
  }

  ModelRef _ref(String username) {
    final seed = _seed(username);
    return ModelRef(
      id: username,
      username: username,
      displayName: seed?.name ?? (username == viewer ? viewerName : username),
      avatarUrl: sampleAvatarAsset(username),
    );
  }

  List<PortfolioItem> _portfolioOf(_Seed seed) {
    final base = DateTime(2026, 9, 12);
    return <PortfolioItem>[
      for (var i = 0; i < 4; i++)
        PortfolioItem(
          id: '${seed.username}-p$i',
          kind: i.isEven ? PortfolioKind.walk : PortfolioKind.shoot,
          title: i.isEven ? 'Runway show ${i + 1}' : 'Campaign shoot ${i + 1}',
          occurredOn: base.subtract(Duration(days: 30 * i)),
          mediaUrl: seed.look == null
              ? sampleAvatarAsset(seed.username)
              : sampleLookAsset(seed.look!),
        ),
    ];
  }

  MyModelProfile _mine() =>
      _own.putIfAbsent(viewer, () => const MyModelProfile());

  bool _overlaps(DateTime aStart, DateTime aEnd, ModelBooking other) =>
      !aStart.isAfter(other.endsOn) && !aEnd.isBefore(other.startsOn);

  bool _isAdultModel(String username) {
    final seed = _seed(username);
    if (seed != null) return !seed.minor;
    return _own.containsKey(username);
  }

  @override
  Future<List<ModelSummary>> models({String? city, String? query}) async {
    final needle = query?.trim().toLowerCase() ?? '';
    final place = city?.trim().toLowerCase() ?? '';
    return <ModelSummary>[
      for (final seed in _seeds)
        if (!seed.minor &&
            (place.isEmpty || seed.city.toLowerCase() == place) &&
            (needle.isEmpty ||
                seed.name.toLowerCase().contains(needle) ||
                seed.username.toLowerCase().contains(needle) ||
                seed.city.toLowerCase().contains(needle)))
          ModelSummary(
            person: _ref(seed.username),
            headline: seed.headline,
            city: seed.city,
            heightCm: seed.height,
            bookable: seed.bookable,
            coverUrl: seed.look == null
                ? sampleAvatarAsset(seed.username)
                : sampleLookAsset(seed.look!),
          ),
    ];
  }

  @override
  Future<PagedPage<ModelSummary>> modelsPage({
    String? city,
    String? query,
    String? cursor,
  }) async => pageOfList(await models(city: city, query: query), cursor);

  @override
  Future<ModelProfile> model(String username) async {
    final seed = _seed(username);
    if (seed == null || seed.minor) {
      throw StateError('No model $username');
    }
    final portfolio = _portfolioOf(seed);
    return ModelProfile(
      person: _ref(username),
      headline: seed.headline,
      bio:
          'Based in ${seed.city}. Available for runway, editorial and '
          'lookbook work.',
      heightCm: seed.height,
      sizes: seed.sizes,
      city: seed.city,
      bookable: seed.bookable,
      walksCount: portfolio.where((i) => i.kind == PortfolioKind.walk).length,
      shootsCount: portfolio.where((i) => i.kind == PortfolioKind.shoot).length,
      portfolio: portfolio,
      taggedPostsCount: _taggedLooks(username).length,
      myBookingOpen: seed.bookable && _canBook() && username != viewer,
    );
  }

  @override
  Future<PagedPage<TaggedLook>> taggedLooksPage(
    String username, {
    String? cursor,
  }) async => pageOfList(_taggedLooks(username), cursor);

  List<TaggedLook> _taggedLooks(String username) => <TaggedLook>[
    for (final entry in _posts.entries)
      if (entry.value.contains(username))
        TaggedLook(
          id: entry.key,
          caption: 'Tagged look',
          imageUrl: entry.key.startsWith('post-')
              ? sampleLookAsset(entry.key.substring(5))
              : null,
        ),
  ];

  @override
  Future<MyModelProfile> myProfile() async {
    final mine = _mine();
    return mine.copyWith(portfolio: mine.portfolio);
  }

  @override
  Future<MyModelProfile> saveMyProfile(MyModelProfile profile) async {
    maybeFailNext();
    final kept = _mine().portfolio;
    return _own[viewer] = profile.copyWith(portfolio: kept);
  }

  @override
  Future<PortfolioItem> addPortfolioItem({
    required PortfolioKind kind,
    required String title,
    required DateTime occurredOn,
    String? eventId,
    String? mediaUrl,
  }) async {
    maybeFailNext();
    final item = PortfolioItem(
      id: 'portfolio-${++_sequence}',
      kind: kind,
      title: title,
      occurredOn: occurredOn,
      eventId: eventId,
      mediaUrl: mediaUrl,
    );
    final mine = _mine();
    _own[viewer] = mine.copyWith(
      portfolio: <PortfolioItem>[...mine.portfolio, item],
    );
    return item;
  }

  @override
  Future<void> removePortfolioItem(String id) async {
    maybeFailNext();
    final mine = _mine();
    _own[viewer] = mine.copyWith(
      portfolio: <PortfolioItem>[
        for (final item in mine.portfolio)
          if (item.id != id) item,
      ],
    );
  }

  @override
  Future<ModelBooking> requestBooking(
    String username,
    BookingRequest request,
  ) async {
    maybeFailNext();
    final seed = _seed(username);
    if (seed == null || seed.minor || !seed.bookable) {
      throw StateError('That model cannot be booked');
    }
    if (!_canBook()) {
      throw StateError('Only designers and organisers aged 18 and over book');
    }
    final start = _day(request.startsOn);
    final end = _day(request.endsOn ?? request.startsOn);
    if (start.isBefore(_day(_now())) || end.isBefore(start)) {
      throw StateError('Pick days from today on');
    }
    for (final other in _bookings) {
      if (other.model.username != username) continue;
      if (other.state == BookingState.accepted &&
          _overlaps(start, end, other)) {
        throw const DateTakenError();
      }
      if (other.state == BookingState.pending &&
          other.requester.username == viewer &&
          other.startsOn == start &&
          other.endsOn == end) {
        throw StateError('You already asked for those days');
      }
    }
    final booking = ModelBooking(
      id: 'booking-${++_sequence}',
      state: BookingState.pending,
      startsOn: start,
      endsOn: end,
      note: request.note,
      rateOfferMinor: request.rateOfferMinor,
      currency: request.currency,
      model: _ref(username),
      requester: _ref(viewer),
      eventId: request.eventId,
    );
    _bookings.add(booking);
    return booking;
  }

  @override
  Future<PagedPage<ModelBooking>> bookingsPage(
    BookingSide side, {
    BookingState? state,
    String? cursor,
  }) async => pageOfList(<ModelBooking>[
    for (final booking in _bookings)
      if ((side == BookingSide.model
              ? booking.model.username == viewer
              : booking.requester.username == viewer) &&
          (state == null || booking.state == state))
        booking,
  ], cursor);

  Future<ModelBooking> _update(
    String id,
    bool Function(ModelBooking) allowed,
    BookingState next,
  ) async {
    maybeFailNext();
    final index = _bookings.indexWhere((b) => b.id == id);
    if (index < 0) throw StateError('No booking $id');
    final booking = _bookings[index];
    if (!allowed(booking)) throw StateError('That booking cannot change');
    if (next == BookingState.accepted) {
      for (final other in _bookings) {
        if (other.id != id &&
            other.model.username == booking.model.username &&
            other.state == BookingState.accepted &&
            _overlaps(booking.startsOn, booking.endsOn, other)) {
          throw const DateTakenError();
        }
      }
    }
    return _bookings[index] = booking.withState(next);
  }

  @override
  Future<ModelBooking> accept(String id) => _update(
    id,
    (b) => b.state == BookingState.pending && b.model.username == viewer,
    BookingState.accepted,
  );

  @override
  Future<ModelBooking> decline(String id) => _update(
    id,
    (b) => b.state == BookingState.pending && b.model.username == viewer,
    BookingState.declined,
  );

  @override
  Future<ModelBooking> cancel(String id) => _update(
    id,
    (b) =>
        (b.state == BookingState.pending || b.state == BookingState.accepted) &&
        (b.requester.username == viewer || b.model.username == viewer),
    BookingState.cancelled,
  );

  @override
  Future<List<ModelRef>> setPostModelTags(
    String postId,
    List<String> usernames,
  ) async {
    maybeFailNext();
    final unique = <String>{...usernames}.toList();
    if (unique.length > maxModelTags) {
      throw const ModelTagError(
        'Tag at most $maxModelTags models',
        code: 'too_many',
      );
    }
    for (final username in unique) {
      final seed = _seed(username);
      if (seed != null && seed.minor) {
        throw const ModelTagError(
          'That account cannot be tagged',
          code: 'minor',
        );
      }
      if (!_isAdultModel(username)) {
        throw const ModelTagError(
          'That account is not a model',
          code: 'not_model',
        );
      }
    }
    _posts[postId] = unique;
    return <ModelRef>[for (final username in unique) _ref(username)];
  }

  @override
  Future<void> removeMyTag(String postId) async {
    maybeFailNext();
    _posts[postId] = <String>[
      for (final username in _posts[postId] ?? const <String>[])
        if (username != viewer) username,
    ];
  }

  /// The models tagged in [postId], for tests and the seeded sample look.
  List<ModelRef> tagsOf(String postId) => <ModelRef>[
    for (final username in _posts[postId] ?? const <String>[]) _ref(username),
  ];
}
