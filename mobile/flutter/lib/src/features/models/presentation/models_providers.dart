import 'package:apparule/src/core/paging/paged_notifier.dart';
import 'package:apparule/src/core/paging/paged_state.dart';
import 'package:apparule/src/features/models/data/models_repository.dart';
import 'package:apparule/src/features/models/domain/model_models.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show FutureProviderFamily;

/// The discovery list for a search query (name or city), in pages; empty
/// lists all.
class ModelsListNotifier extends PagedNotifier<ModelSummary> {
  ModelsListNotifier(this.query);

  final String query;

  @override
  Future<PagedPage<ModelSummary>> fetchPage(String? cursor) => ref
      .read(modelsRepositoryProvider)
      .modelsPage(query: query, cursor: cursor);

  @override
  Object keyOf(ModelSummary item) => item.person.username;
}

// A family provider has no writable declared type.
// ignore: specify_nonobvious_property_types
final modelsListProvider = AsyncNotifierProvider.autoDispose
    .family<ModelsListNotifier, PagedState<ModelSummary>, String>(
      ModelsListNotifier.new,
    );

final FutureProviderFamily<ModelProfile, String> modelProfileProvider =
    FutureProvider.autoDispose.family<ModelProfile, String>(
      (ref, username) => ref.watch(modelsRepositoryProvider).model(username),
    );

/// The looks a model is tagged in, in pages.
class ModelTaggedLooksNotifier extends PagedNotifier<TaggedLook> {
  ModelTaggedLooksNotifier(this.username);

  final String username;

  @override
  Future<PagedPage<TaggedLook>> fetchPage(String? cursor) => ref
      .read(modelsRepositoryProvider)
      .taggedLooksPage(username, cursor: cursor);

  @override
  Object keyOf(TaggedLook item) => item.id;
}

// A family provider has no writable declared type.
// ignore: specify_nonobvious_property_types
final modelTaggedLooksProvider = AsyncNotifierProvider.autoDispose
    .family<ModelTaggedLooksNotifier, PagedState<TaggedLook>, String>(
      ModelTaggedLooksNotifier.new,
    );

final FutureProvider<MyModelProfile> myModelProfileProvider =
    FutureProvider.autoDispose<MyModelProfile>(
      (ref) => ref.watch(modelsRepositoryProvider).myProfile(),
    );

/// One side of the viewer's bookings, in pages.
class BookingsNotifier extends PagedNotifier<ModelBooking> {
  BookingsNotifier(this.side);

  final BookingSide side;

  @override
  Future<PagedPage<ModelBooking>> fetchPage(String? cursor) =>
      ref.read(modelsRepositoryProvider).bookingsPage(side, cursor: cursor);

  @override
  Object keyOf(ModelBooking item) => item.id;
}

// A family provider has no writable declared type.
// ignore: specify_nonobvious_property_types
final bookingsProvider = AsyncNotifierProvider.autoDispose
    .family<BookingsNotifier, PagedState<ModelBooking>, BookingSide>(
      BookingsNotifier.new,
    );

/// The models tagged in a post after the viewer changed them, by post id;
/// a post with no entry shows the tags it arrived with.
final NotifierProvider<ModelTagOverrides, Map<String, List<ModelRef>>>
modelTagOverridesProvider =
    NotifierProvider<ModelTagOverrides, Map<String, List<ModelRef>>>(
      ModelTagOverrides.new,
    );

class ModelTagOverrides extends Notifier<Map<String, List<ModelRef>>> {
  @override
  Map<String, List<ModelRef>> build() => const <String, List<ModelRef>>{};

  void set(String postId, List<ModelRef> tags) =>
      state = <String, List<ModelRef>>{...state, postId: tags};
}
