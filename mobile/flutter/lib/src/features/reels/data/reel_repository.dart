import 'package:apparule/src/features/reels/domain/reel.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Reels: the viewer lists, like and repost toggles, posting and the view
/// counts a profile shows.
abstract class ReelRepository {
  /// Newest first; [following] limits to designers the viewer follows.
  Future<List<Reel>> reels({bool following = false});

  Future<Reel> reel(String id);

  Future<Reel> toggleLike(String id);

  Future<Reel> toggleRepost(String id);

  Future<Reel> toggleSave(String id);

  /// Posts a Reel by the viewer (designer accounts only).
  Future<Reel> post({
    required String posterAsset,
    required Duration duration,
    String? caption,
    String? lookPostId,
  });

  /// The Reels of [username], newest first, with view counts.
  Future<List<Reel>> viewsFor(String username);
}

/// Overridden per entrypoint (di.dart).
final reelRepositoryProvider = Provider<ReelRepository>(
  (ref) => throw UnimplementedError(
    'reelRepositoryProvider is overridden by fakeRepositoryOverrides',
  ),
);
