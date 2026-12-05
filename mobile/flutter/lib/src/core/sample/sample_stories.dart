import 'package:apparule/src/core/sample/sample_clock.dart';

/// One story item. It expires exactly 24 hours after it was posted.
class SampleStoryItem {
  const SampleStoryItem({
    required this.id,
    required this.author,
    required this.still,
    required this.postedAgo,
    this.caption,
    this.lookPostId,
    this.sponsoredCampaignId,
    this.seen = false,
    this.viewers = const <String>[],
  });

  final String id;
  final String author;
  final String still;
  final Duration postedAgo;
  final String? caption;

  /// The post whose look the tag shows.
  final String? lookPostId;

  /// Set on a sponsored story.
  final String? sponsoredCampaignId;
  final bool seen;

  /// Usernames who saw it (own stories).
  final List<String> viewers;

  DateTime get createdAt => sampleAgo(postedAgo);
  DateTime get expiresAt => createdAt.add(const Duration(hours: 24));
}

/// The stories. Six distinct faces in the tray: House of Ade (live ring,
/// first), the viewer, Kola Studio, Atelier Zainab, Nneka and Tolu.
const List<SampleStoryItem> sampleStories = <SampleStoryItem>[
  SampleStoryItem(
    id: 'story-own-1',
    author: 'kiki.adeyemi',
    still: 'kente-dress',
    postedAgo: Duration(hours: 3),
    caption: 'Fitting tomorrow',
    viewers: <String>['nneka.obi', 'chidi.okafor', 'tolu.adeyemi'],
  ),
  SampleStoryItem(
    id: 'story-kola-1',
    author: 'kola.studio',
    still: 'agbada-suit',
    postedAgo: Duration(hours: 2),
    caption: 'Teal kaftan with hand embroidery, cut to your measure.',
    lookPostId: 'post-kola-ankara-suit',
  ),
  SampleStoryItem(
    id: 'story-kola-2',
    author: 'kola.studio',
    still: 'wax-couple',
    postedAgo: Duration(hours: 1),
    caption: 'Matching sets, one fitting.',
    lookPostId: 'post-kola-wax-couple',
  ),
  SampleStoryItem(
    id: 'story-zainab-1',
    author: 'atelier.zainab',
    still: 'ivory-mermaid-gown',
    postedAgo: Duration(hours: 6),
    caption: 'Fitting day',
    lookPostId: 'post-zainab-strapless',
  ),
  SampleStoryItem(
    id: 'story-nneka-1',
    author: 'nneka.obi',
    still: 'aso-ebi-set',
    postedAgo: Duration(hours: 8),
    seen: true,
    caption: 'My aso ebi is ready',
  ),
  SampleStoryItem(
    id: 'story-tolu-1',
    author: 'tolu.adeyemi',
    still: 'red-gown',
    postedAgo: Duration(hours: 10),
    seen: true,
  ),
  SampleStoryItem(
    id: 'story-ad-1',
    author: 'house.of.ade',
    still: 'royal-agbada',
    postedAgo: Duration(hours: 1),
    caption: 'Aso oke, cut to your measure',
    sponsoredCampaignId: 'cmp-ade-aso-oke',
  ),
];
