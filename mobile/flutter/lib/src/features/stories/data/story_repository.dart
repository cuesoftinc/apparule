import 'package:apparule/src/features/stories/domain/story.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Stories: the tray, a group, seen state, viewers, posting and deleting.
/// Areas may add methods; none are renamed or removed.
abstract class StoryRepository {
  /// Live ring first, then Your Story, then followed (unseen before seen).
  Future<List<StoryTrayEntry>> tray();

  /// The unexpired items of [username], oldest first.
  Future<StoryGroup> group(String username);

  /// Marks one item seen; its ring turns grey when all are seen.
  Future<void> markSeen(String itemId);

  /// Who saw an own item.
  Future<List<StoryViewer>> viewers(String itemId);

  /// Posts an own story from a look still or a picked photo.
  Future<StoryItem> post({required String mediaAsset, String? caption});

  /// Deletes an own item.
  Future<void> delete(String itemId);
}

/// Overridden per entrypoint (di.dart).
final storyRepositoryProvider = Provider<StoryRepository>(
  (ref) => throw UnimplementedError(
    'storyRepositoryProvider is overridden by fakeRepositoryOverrides',
  ),
);
