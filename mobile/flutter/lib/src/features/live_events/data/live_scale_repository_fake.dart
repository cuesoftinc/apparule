import 'package:apparule/src/features/live_events/data/live_scale_repository.dart';
import 'package:apparule/src/features/live_events/domain/live_scale.dart';

/// A show's looks in memory: where no API runs, and the default of tests.
class LiveScaleRepositoryFake implements LiveScaleRepository {
  LiveScaleRepositoryFake({
    List<LiveLook> looks = const <LiveLook>[],
    List<LiveHighlight> highlights = const <LiveHighlight>[],
  }) : _looks = List<LiveLook>.of(looks),
       _highlights = List<LiveHighlight>.of(highlights);

  final List<LiveLook> _looks;
  final List<LiveHighlight> _highlights;
  final List<String> shown = <String>[];
  final List<(int, int)> clips = <(int, int)>[];
  final List<String> posted = <String>[];
  final List<List<String>> orders = <List<String>>[];
  final List<String> hidden = <String>[];
  final List<String> muted = <String>[];
  LiveAccess access = LiveAccess.free;

  @override
  Future<List<LiveLook>> looks(String streamId) async =>
      List<LiveLook>.unmodifiable(_looks);

  @override
  Future<List<LiveLook>> setLooks(
    String streamId,
    List<String> postIds,
  ) async {
    orders.add(List<String>.of(postIds));
    final before = <String, LiveLook>{for (final l in _looks) l.postId: l};
    _looks
      ..clear()
      ..addAll(<LiveLook>[
        for (final id in postIds)
          before[id] ??
              LiveLook(
                id: 'look-$id',
                postId: id,
                caption: id,
                designerName: '',
              ),
      ]);
    return List<LiveLook>.unmodifiable(_looks);
  }

  @override
  Future<void> hideComment(String streamId, String commentId) async {
    hidden.add(commentId);
  }

  @override
  Future<void> muteViewer(String streamId, String accountId) async {
    muted.add(accountId);
  }

  @override
  Future<void> showLook(String streamId, String lookId) async {
    shown.add(lookId);
    for (var i = 0; i < _looks.length; i++) {
      final l = _looks[i];
      _looks[i] = LiveLook(
        id: l.id,
        postId: l.postId,
        caption: l.caption,
        designerName: l.designerName,
        coverUrl: l.coverUrl,
        priceMinor: l.priceMinor,
        currency: l.currency,
        current: l.id == lookId,
      );
    }
  }

  @override
  Future<LiveHighlight> clip(
    String streamId, {
    required int startS,
    required int endS,
  }) async {
    clips.add((startS, endS));
    final made = LiveHighlight(
      id: 'hl-${_highlights.length + 1}',
      startS: startS,
      endS: endS,
      status: HighlightStatus.requested,
    );
    _highlights.add(made);
    return made;
  }

  @override
  Future<List<LiveHighlight>> highlights(String streamId) async =>
      List<LiveHighlight>.unmodifiable(_highlights);

  @override
  Future<void> postHighlight(String streamId, String highlightId) async {
    posted.add(highlightId);
  }

  @override
  Future<void> setAccess(String streamId, LiveAccess value) async {
    access = value;
  }
}

/// The running order the sample (fake) runs show: three looks of the sample
/// posts, the second on the runway now.
const List<LiveLook> sampleRunwayLooks = <LiveLook>[
  LiveLook(
    id: 'look-1',
    postId: 'post-marchetti-agbada-suit',
    caption: 'Agbada Suit',
    designerName: 'Marchetti',
    priceMinor: 24000,
    currency: 'GBP',
  ),
  LiveLook(
    id: 'look-2',
    postId: 'post-ifeoma-lace-gown',
    caption: 'Lace Gown',
    designerName: 'Ifeoma',
    priceMinor: 18500,
    currency: 'GBP',
    current: true,
  ),
  LiveLook(
    id: 'look-3',
    postId: 'post-kemi-lace-asoebi',
    caption: 'Lace Aso Ebi',
    designerName: 'Kemi',
    currency: 'GBP',
  ),
];
