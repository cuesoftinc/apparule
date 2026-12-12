import 'package:apparule/src/core/paging/paged_state.dart';
import 'package:apparule/src/features/models/data/models_repository_fake.dart';
import 'package:apparule/src/features/models/domain/model_models.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Models: discovery, the portfolio profile, bookings and look tags.
abstract class ModelsRepository {
  /// Bookable and not bookable models, never a minor's; [city] and [query]
  /// (name or username) narrow the list.
  Future<List<ModelSummary>> models({String? city, String? query});

  /// One page of [models].
  Future<PagedPage<ModelSummary>> modelsPage({
    String? city,
    String? query,
    String? cursor,
  });

  Future<ModelProfile> model(String username);

  /// One page of the looks [username] is tagged in.
  Future<PagedPage<TaggedLook>> taggedLooksPage(
    String username, {
    String? cursor,
  });

  Future<MyModelProfile> myProfile();

  Future<MyModelProfile> saveMyProfile(MyModelProfile profile);

  Future<PortfolioItem> addPortfolioItem({
    required PortfolioKind kind,
    required String title,
    required DateTime occurredOn,
    String? eventId,
    String? mediaUrl,
  });

  Future<void> removePortfolioItem(String id);

  /// Sends a booking request; throws [DateTakenError] when the model has an
  /// accepted booking over those days.
  Future<ModelBooking> requestBooking(String username, BookingRequest request);

  Future<PagedPage<ModelBooking>> bookingsPage(
    BookingSide side, {
    BookingState? state,
    String? cursor,
  });

  Future<ModelBooking> accept(String id);

  Future<ModelBooking> decline(String id);

  Future<ModelBooking> cancel(String id);

  /// Replaces the models tagged in a look the viewer posted; more than
  /// [maxModelTags], an account with no model role or a minor throws
  /// [ModelTagError].
  Future<List<ModelRef>> setPostModelTags(
    String postId,
    List<String> usernames,
  );

  /// A tagged model takes their own tag off a look.
  Future<void> removeMyTag(String postId);
}

/// Overridden per entrypoint (di.dart); a scope that sets none reads the
/// in-memory fake.
final Provider<ModelsRepository> modelsRepositoryProvider =
    Provider<ModelsRepository>((ref) => ModelsRepositoryFake());
