import 'package:apparule/src/core/paging/paged_notifier.dart';
import 'package:apparule/src/core/paging/paged_state.dart';
import 'package:apparule/src/features/models/data/models_repository.dart';
import 'package:apparule/src/features/models/domain/model_models.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show FutureProviderFamily;

/// The discovery list for a search query (name or city); empty lists all.
final FutureProviderFamily<List<ModelSummary>, String> modelsListProvider =
    FutureProvider.autoDispose.family<List<ModelSummary>, String>(
      (ref, query) => ref.watch(modelsRepositoryProvider).models(query: query),
    );

final FutureProviderFamily<ModelProfile, String> modelProfileProvider =
    FutureProvider.autoDispose.family<ModelProfile, String>(
      (ref, username) => ref.watch(modelsRepositoryProvider).model(username),
    );

/// The looks that tag a model, a page at a time.
// The family provider type has no public name.
// ignore: specify_nonobvious_property_types
final modelTaggedLooksProvider = AsyncNotifierProvider.autoDispose
    .family<ModelTaggedLooksNotifier, PagedState<TaggedLook>, String>(
      ModelTaggedLooksNotifier.new,
    );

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

final FutureProvider<MyModelProfile> myModelProfileProvider =
    FutureProvider.autoDispose<MyModelProfile>(
      (ref) => ref.watch(modelsRepositoryProvider).myProfile(),
    );

final FutureProviderFamily<List<ModelBooking>, BookingSide> bookingsProvider =
    FutureProvider.autoDispose.family<List<ModelBooking>, BookingSide>(
      (ref, side) => ref.watch(modelsRepositoryProvider).bookings(side),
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
