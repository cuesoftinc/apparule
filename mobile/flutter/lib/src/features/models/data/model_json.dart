import 'package:apparule/src/core/data/api_json.dart';
import 'package:apparule/src/features/models/domain/model_models.dart';

ModelRef modelRefFromJson(Map<String, dynamic> json) {
  final ref = AccountRef.fromJson(json);
  return ModelRef(
    id: ref.id,
    username: ref.username,
    displayName: ref.displayName,
    avatarUrl: ref.avatarUrl,
    verified: ref.verified,
  );
}

ModelSizes sizesFromJson(Object? value) {
  final json = mapOf(value);
  return ModelSizes(
    bustCm: (json['bust_cm'] as num?)?.toInt(),
    waistCm: (json['waist_cm'] as num?)?.toInt(),
    hipCm: (json['hip_cm'] as num?)?.toInt(),
    shoeEu: (json['shoe_eu'] as num?)?.toInt(),
    dress: json['dress'] as String?,
  );
}

Map<String, Object?> sizesToJson(ModelSizes sizes) => <String, Object?>{
  'bust_cm': sizes.bustCm,
  'waist_cm': sizes.waistCm,
  'hip_cm': sizes.hipCm,
  'shoe_eu': sizes.shoeEu,
  'dress': sizes.dress,
};

PortfolioItem portfolioItemFromJson(Map<String, dynamic> json) => PortfolioItem(
  id: json['id'] as String,
  kind: json['kind'] == 'shoot' ? PortfolioKind.shoot : PortfolioKind.walk,
  title: json['title'] as String? ?? '',
  occurredOn: DateTime.parse(json['occurred_on'] as String),
  eventId: json['event_id'] as String?,
  mediaId: json['media_id'] as String?,
  mediaUrl: json['media_url'] as String?,
);

ModelSummary modelSummaryFromJson(Map<String, dynamic> json) => ModelSummary(
  person: modelRefFromJson(mapOf(json['person'])),
  headline: json['headline'] as String? ?? '',
  city: json['city'] as String?,
  heightCm: (json['height_cm'] as num?)?.toInt(),
  bookable: json['bookable'] as bool? ?? true,
  coverUrl: json['cover_url'] as String?,
);

ModelProfile modelProfileFromJson(Map<String, dynamic> json) {
  final portfolio = <PortfolioItem>[
    for (final item in listOf(json['portfolio'])) portfolioItemFromJson(item),
  ];
  return ModelProfile(
    person: modelRefFromJson(mapOf(json['person'])),
    headline: json['headline'] as String? ?? '',
    bio: json['bio'] as String? ?? '',
    heightCm: (json['height_cm'] as num?)?.toInt(),
    sizes: sizesFromJson(json['sizes']),
    city: json['city'] as String?,
    bookable: json['bookable'] as bool? ?? true,
    walksCount:
        (json['walks_count'] as num?)?.toInt() ??
        portfolio.where((i) => i.kind == PortfolioKind.walk).length,
    shootsCount:
        (json['shoots_count'] as num?)?.toInt() ??
        portfolio.where((i) => i.kind == PortfolioKind.shoot).length,
    portfolio: portfolio,
    taggedPostsCount: (json['tagged_posts_count'] as num?)?.toInt() ?? 0,
    myBookingOpen: json['my_booking_open'] as bool? ?? false,
  );
}

MyModelProfile myModelProfileFromJson(Map<String, dynamic> json) =>
    MyModelProfile(
      headline: json['headline'] as String? ?? '',
      bio: json['bio'] as String? ?? '',
      heightCm: (json['height_cm'] as num?)?.toInt(),
      sizes: sizesFromJson(json['sizes']),
      city: json['city'] as String?,
      bookable: json['bookable'] as bool? ?? true,
      rateNote: json['rate_note'] as String? ?? '',
      portfolio: <PortfolioItem>[
        for (final item in listOf(json['portfolio']))
          portfolioItemFromJson(item),
      ],
    );

Map<String, Object?> myModelProfileToJson(MyModelProfile profile) =>
    <String, Object?>{
      'headline': profile.headline,
      'bio': profile.bio,
      'height_cm': profile.heightCm,
      'sizes': sizesToJson(profile.sizes),
      'city': profile.city,
      'bookable': profile.bookable,
      'rate_note': profile.rateNote,
    };

TaggedLook taggedLookFromJson(Map<String, dynamic> json) {
  final media = listOf(json['media']);
  return TaggedLook(
    id: json['id'] as String,
    caption: json['caption'] as String? ?? '',
    imageUrl: media.isEmpty
        ? json['cover_url'] as String?
        : media.first['url'] as String?,
    designer: AccountRef.maybe(json['designer'])?.displayName,
  );
}

BookingState bookingStateFromJson(Object? value) => switch (value) {
  'accepted' => BookingState.accepted,
  'declined' => BookingState.declined,
  'cancelled' => BookingState.cancelled,
  _ => BookingState.pending,
};

ModelBooking bookingFromJson(Map<String, dynamic> json) {
  final event = json['event'];
  return ModelBooking(
    id: json['id'] as String,
    state: bookingStateFromJson(json['state']),
    startsOn: DateTime.parse(json['starts_on'] as String),
    endsOn: DateTime.parse(
      (json['ends_on'] ?? json['starts_on']) as String,
    ),
    note: json['note'] as String? ?? '',
    rateOfferMinor: (json['rate_offer_minor'] as num?)?.toInt(),
    currency: json['currency'] as String?,
    model: modelRefFromJson(mapOf(json['model'])),
    requester: modelRefFromJson(mapOf(json['requester'])),
    eventId: event is Map<String, dynamic> ? event['id'] as String? : null,
    eventTitle: event is Map<String, dynamic>
        ? event['title'] as String?
        : null,
  );
}

String isoDay(DateTime day) =>
    '${day.year.toString().padLeft(4, '0')}-'
    '${day.month.toString().padLeft(2, '0')}-'
    '${day.day.toString().padLeft(2, '0')}';
