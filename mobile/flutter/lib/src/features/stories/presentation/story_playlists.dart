import 'dart:async';

import 'package:apparule/src/features/reels/presentation/reel_playlists.dart';
import 'package:apparule/src/features/stories/data/story_repository.dart';
import 'package:apparule/src/features/stories/domain/story.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Story clip URLs read again after the one a group carried went stale or
/// failed to open, by item id, with when each was read. The same rule as
/// the Reels ([ReelPlaylists]): a URL older than [playlistFreshFor] is read
/// again before a player opens it, and a clip that fails to load is read
/// again once before the retry pill shows.
class StoryPlaylists
    extends Notifier<Map<String, ({String url, DateTime at})>> {
  final Map<String, Future<String?>> _reading = <String, Future<String?>>{};

  @override
  Map<String, ({String url, DateTime at})> build() =>
      const <String, ({String url, DateTime at})>{};

  /// The clip for [item]: the newer of the URL it carries and the one read
  /// again here, with when it goes stale.
  static ReelPlaylist of(
    StoryItem item,
    ({String url, DateTime at})? fresh,
  ) {
    final read = item.fetchedAt;
    if (fresh != null && (read == null || fresh.at.isAfter(read))) {
      return (url: fresh.url, staleAt: fresh.at.add(playlistFreshFor));
    }
    return (url: item.videoUrl, staleAt: read?.add(playlistFreshFor));
  }

  /// Reads [item]'s group again for a fresh clip URL; null when the read
  /// fails or the item is gone. Concurrent asks share one read.
  Future<String?> refresh(StoryItem item) =>
      _reading[item.id] ??= _readOnce(item);

  Future<String?> _readOnce(StoryItem item) async {
    try {
      return await _read(item);
    } finally {
      // The removed entry is this very read; nothing waits on it here.
      unawaited(_reading.remove(item.id));
    }
  }

  Future<String?> _read(StoryItem item) async {
    try {
      final group = await ref.read(storyRepositoryProvider).group(item.author);
      final again = group.items.where((i) => i.id == item.id).firstOrNull;
      final url = again?.videoUrl;
      if (again == null || url == null || !ref.mounted) return null;
      state = <String, ({String url, DateTime at})>{
        ...state,
        item.id: (url: url, at: again.fetchedAt ?? DateTime.now()),
      };
      return url;
    } on Object {
      return null;
    }
  }
}

final NotifierProvider<StoryPlaylists, Map<String, ({String url, DateTime at})>>
storyPlaylistsProvider =
    NotifierProvider<StoryPlaylists, Map<String, ({String url, DateTime at})>>(
      StoryPlaylists.new,
    );
