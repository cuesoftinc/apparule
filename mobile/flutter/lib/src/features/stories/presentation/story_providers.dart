import 'package:apparule/src/features/stories/data/story_repository.dart';
import 'package:apparule/src/features/stories/domain/story.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// One account's unexpired stories, oldest first.
// ignore: specify_nonobvious_property_types
final storyGroupProvider = FutureProvider.autoDispose
    .family<StoryGroup, String>(
      (ref, username) => ref.watch(storyRepositoryProvider).group(username),
    );

/// Who saw one own item, newest first.
// ignore: specify_nonobvious_property_types
final storyViewersProvider = FutureProvider.autoDispose
    .family<List<StoryViewer>, String>(
      (ref, itemId) => ref.watch(storyRepositoryProvider).viewers(itemId),
    );

/// The signed-in account's own stories (the tray's own ring names it).
// ignore: specify_nonobvious_property_types
final ownStoryGroupProvider = FutureProvider.autoDispose<StoryGroup>((
  ref,
) async {
  final repo = ref.watch(storyRepositoryProvider);
  final tray = await repo.tray();
  final own = tray.firstWhere((e) => e.kind == StoryTrayKind.own);
  return repo.group(own.username);
});

/// Whether a story of the signed-in account's is up: where no story can be
/// made, the own ring opens it, and with none up there is nothing to open.
final FutureProvider<bool> ownStoryUpProvider =
    FutureProvider.autoDispose<bool>((ref) async {
      final tray = await ref.watch(storyRepositoryProvider).tray();
      return tray.any((e) => e.kind == StoryTrayKind.own && e.hasStory);
    });
