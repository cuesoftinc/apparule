import 'dart:async';

import 'package:apparule/src/features/reels/data/reel_repository.dart';
import 'package:apparule/src/features/reels/domain/reel.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// How long a playlist URL is trusted after it was read. The API signs it
/// for 15 minutes (docs/social-contract.md, Playback); a player opened after
/// this reads the Reel again first, so it never opens an expired URL.
const Duration playlistFreshFor = Duration(minutes: 10);

/// A Reel's playlist as a player should open it: the URL and the moment it
/// goes stale (null when the Reel never came from the server).
typedef ReelPlaylist = ({String? url, DateTime? staleAt});

/// Playlists read again after the one a list carried went stale or failed
/// to open, by Reel id, with when each was read. Every surface that plays a
/// Reel (the Home feed card, the Reels tab, an opened Reel from a profile,
/// Explore, a runway or a link) reads its playlist through [of], so a fresh
/// URL read for one reaches all of them.
class ReelPlaylists extends Notifier<Map<String, ({String url, DateTime at})>> {
  final Map<String, Future<String?>> _reading = <String, Future<String?>>{};

  @override
  Map<String, ({String url, DateTime at})> build() =>
      const <String, ({String url, DateTime at})>{};

  /// The playlist for [reel]: the newer of the one it carries and the one
  /// read again here.
  static ReelPlaylist of(
    Reel reel,
    ({String url, DateTime at})? fresh,
  ) {
    final read = reel.fetchedAt;
    if (fresh != null && (read == null || fresh.at.isAfter(read))) {
      return (url: fresh.url, staleAt: fresh.at.add(playlistFreshFor));
    }
    return (url: reel.videoAsset, staleAt: read?.add(playlistFreshFor));
  }

  /// Reads Reel [id] again for a fresh playlist URL; null when the read
  /// fails or the Reel no longer has one. Concurrent asks share one read.
  Future<String?> refresh(String id) => _reading[id] ??= _readOnce(id);

  Future<String?> _readOnce(String id) async {
    try {
      return await _read(id);
    } finally {
      // The removed entry is this very read; nothing waits on it here.
      unawaited(_reading.remove(id));
    }
  }

  Future<String?> _read(String id) async {
    try {
      final reel = await ref.read(reelRepositoryProvider).reel(id);
      final url = reel.videoAsset;
      if (url == null || !ref.mounted) return null;
      state = <String, ({String url, DateTime at})>{
        ...state,
        id: (url: url, at: reel.fetchedAt ?? DateTime.now()),
      };
      return url;
    } on Object {
      return null;
    }
  }
}

final NotifierProvider<ReelPlaylists, Map<String, ({String url, DateTime at})>>
reelPlaylistsProvider =
    NotifierProvider<ReelPlaylists, Map<String, ({String url, DateTime at})>>(
      ReelPlaylists.new,
    );
