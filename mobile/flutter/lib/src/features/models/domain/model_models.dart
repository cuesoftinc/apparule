import 'package:flutter/foundation.dart';

/// The most models one look can tag.
const int maxModelTags = 5;

/// A model as another screen names them: a tag chip, a booking side.
@immutable
class ModelRef {
  const ModelRef({
    required this.id,
    required this.username,
    required this.displayName,
    this.avatarUrl,
    this.verified = false,
  });

  final String id;
  final String username;
  final String displayName;
  final String? avatarUrl;
  final bool verified;
}

@immutable
class ModelSizes {
  const ModelSizes({
    this.bustCm,
    this.waistCm,
    this.hipCm,
    this.shoeEu,
    this.dress,
  });

  final int? bustCm;
  final int? waistCm;
  final int? hipCm;
  final int? shoeEu;
  final String? dress;

  bool get isEmpty =>
      bustCm == null &&
      waistCm == null &&
      hipCm == null &&
      shoeEu == null &&
      (dress == null || dress!.isEmpty);
}

enum PortfolioKind { walk, shoot }

@immutable
class PortfolioItem {
  const PortfolioItem({
    required this.id,
    required this.kind,
    required this.title,
    required this.occurredOn,
    this.eventId,
    this.mediaId,
    this.mediaUrl,
  });

  final String id;
  final PortfolioKind kind;
  final String title;
  final DateTime occurredOn;
  final String? eventId;
  final String? mediaId;

  /// The picture on the 3:4 portfolio tile.
  final String? mediaUrl;
}

/// One tile of the discovery grid.
@immutable
class ModelSummary {
  const ModelSummary({
    required this.person,
    required this.headline,
    this.city,
    this.heightCm,
    this.bookable = true,
    this.coverUrl,
  });

  final ModelRef person;
  final String headline;
  final String? city;
  final int? heightCm;
  final bool bookable;
  final String? coverUrl;
}

/// A look the model is tagged in.
@immutable
class TaggedLook {
  const TaggedLook({
    required this.id,
    required this.caption,
    this.imageUrl,
    this.designer,
  });

  final String id;
  final String caption;
  final String? imageUrl;
  final String? designer;
}

/// A model's portfolio profile as anyone sees it.
@immutable
class ModelProfile {
  const ModelProfile({
    required this.person,
    required this.headline,
    required this.bio,
    required this.sizes,
    required this.bookable,
    required this.walksCount,
    required this.shootsCount,
    required this.portfolio,
    this.heightCm,
    this.city,
    this.taggedPostsCount = 0,
    this.myBookingOpen = false,
  });

  final ModelRef person;
  final String headline;
  final String bio;
  final int? heightCm;
  final ModelSizes sizes;
  final String? city;
  final bool bookable;
  final int walksCount;
  final int shootsCount;
  final List<PortfolioItem> portfolio;
  final int taggedPostsCount;

  /// The viewer may send a booking request to this model.
  final bool myBookingOpen;
}

/// The signed-in model's own editable profile.
@immutable
class MyModelProfile {
  const MyModelProfile({
    this.headline = '',
    this.bio = '',
    this.heightCm,
    this.sizes = const ModelSizes(),
    this.city,
    this.bookable = true,
    this.rateNote = '',
    this.portfolio = const <PortfolioItem>[],
  });

  final String headline;
  final String bio;
  final int? heightCm;
  final ModelSizes sizes;
  final String? city;
  final bool bookable;
  final String rateNote;
  final List<PortfolioItem> portfolio;

  MyModelProfile copyWith({
    String? headline,
    String? bio,
    int? heightCm,
    ModelSizes? sizes,
    String? city,
    bool? bookable,
    String? rateNote,
    List<PortfolioItem>? portfolio,
  }) => MyModelProfile(
    headline: headline ?? this.headline,
    bio: bio ?? this.bio,
    heightCm: heightCm ?? this.heightCm,
    sizes: sizes ?? this.sizes,
    city: city ?? this.city,
    bookable: bookable ?? this.bookable,
    rateNote: rateNote ?? this.rateNote,
    portfolio: portfolio ?? this.portfolio,
  );
}

enum BookingState { pending, accepted, declined, cancelled }

/// Which side of a booking the signed-in account is.
enum BookingSide { model, requester }

@immutable
class ModelBooking {
  const ModelBooking({
    required this.id,
    required this.state,
    required this.startsOn,
    required this.endsOn,
    required this.model,
    required this.requester,
    this.note = '',
    this.rateOfferMinor,
    this.currency,
    this.eventId,
    this.eventTitle,
  });

  final String id;
  final BookingState state;
  final DateTime startsOn;
  final DateTime endsOn;
  final String note;
  final int? rateOfferMinor;
  final String? currency;
  final ModelRef model;
  final ModelRef requester;
  final String? eventId;
  final String? eventTitle;

  ModelBooking withState(BookingState next) => ModelBooking(
    id: id,
    state: next,
    startsOn: startsOn,
    endsOn: endsOn,
    note: note,
    rateOfferMinor: rateOfferMinor,
    currency: currency,
    model: model,
    requester: requester,
    eventId: eventId,
    eventTitle: eventTitle,
  );
}

/// The booking request a requester sends.
@immutable
class BookingRequest {
  const BookingRequest({
    required this.startsOn,
    this.endsOn,
    this.eventId,
    this.note = '',
    this.rateOfferMinor,
    this.currency,
  });

  final DateTime startsOn;
  final DateTime? endsOn;
  final String? eventId;
  final String note;
  final int? rateOfferMinor;
  final String? currency;
}

/// The model already has an accepted booking over those days.
class DateTakenError extends StateError {
  DateTakenError() : super('That model is booked on those days');
}

/// The tag set is over [maxModelTags], a tagged account is not a model or is a
/// minor.
class ModelTagError extends StateError {
  ModelTagError(super.message, {this.code});

  final String? code;
}
