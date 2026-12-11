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

final FutureProviderFamily<List<TaggedLook>, String> modelTaggedLooksProvider =
    FutureProvider.autoDispose.family<List<TaggedLook>, String>(
      (ref, username) =>
          ref.watch(modelsRepositoryProvider).taggedLooks(username),
    );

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
