import 'package:apparule/src/core/sample/sample_world.dart';
import 'package:apparule/src/features/reels/data/reel_repository.dart';
import 'package:apparule/src/features/reels/domain/reel.dart';

/// The TEST_MODE Reel fake over the sample world.
class ReelRepositoryFake implements ReelRepository {
  ReelRepositoryFake({
    this.viewer = 'temi.adeyemi',
    this.followed = const <String>{
      'atelier.ifeoma',
      'sartoria.marchetti',
      'kemi.asoebi',
      'maisonadaora',
      'yabathreadclub',
    },
  }) {
    for (final r in sampleReels) {
      final person = sampleOf(r.designer);
      _reels.add(
        Reel(
          id: r.id,
          designer: r.designer,
          displayName: person.displayName,
          avatarAsset: person.avatarAsset,
          caption: r.caption,
          posterAsset: sampleLookAsset(r.poster),
          durationMs: r.durationMs,
          likes: r.likes,
          comments: r.commentCount,
          reposts: r.reposts,
          shares: r.shares,
          views: r.views,
          createdAt: r.createdAt,
          lookPostId: r.lookPostId,
          audioLabel: 'Original audio · ${person.displayName}',
        ),
      );
    }
  }

  final String viewer;
  final Set<String> followed;
  final List<Reel> _reels = <Reel>[];

  List<Reel> get _sorted =>
      List<Reel>.of(_reels)..sort((a, b) => b.createdAt.compareTo(a.createdAt));

  @override
  Future<List<Reel>> reels({bool following = false}) async => following
      ? _sorted.where((r) => followed.contains(r.designer)).toList()
      : _sorted;

  @override
  Future<Reel> reel(String id) async => _reels.firstWhere((r) => r.id == id);

  Reel _replace(String id, Reel Function(Reel r) change) {
    final i = _reels.indexWhere((r) => r.id == id);
    return _reels[i] = change(_reels[i]);
  }

  @override
  Future<Reel> toggleLike(String id) async => _replace(
    id,
    (r) => r.copyWith(liked: !r.liked, likes: r.likes + (r.liked ? -1 : 1)),
  );

  @override
  Future<Reel> toggleRepost(String id) async => _replace(
    id,
    (r) => r.copyWith(
      reposted: !r.reposted,
      reposts: r.reposts + (r.reposted ? -1 : 1),
    ),
  );

  @override
  Future<Reel> post({
    required String posterAsset,
    required Duration duration,
    String? caption,
    String? lookPostId,
  }) async {
    final person = sampleOf(viewer);
    final reel = Reel(
      id: 'reel-own-${_reels.length + 1}',
      designer: viewer,
      displayName: person.displayName,
      avatarAsset: person.avatarAsset,
      caption: caption ?? '',
      posterAsset: posterAsset,
      durationMs: duration.inMilliseconds.clamp(3000, 90000),
      likes: 0,
      comments: 0,
      reposts: 0,
      shares: 0,
      createdAt: sampleNow,
      lookPostId: lookPostId,
      audioLabel: 'Original audio · ${person.displayName}',
    );
    _reels.add(reel);
    return reel;
  }

  @override
  Future<List<Reel>> viewsFor(String username) async =>
      _sorted.where((r) => r.designer == username).toList();
}
