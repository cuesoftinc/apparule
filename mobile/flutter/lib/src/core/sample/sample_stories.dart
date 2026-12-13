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
    this.video = false,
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

  /// A clip of 8 seconds; the still is its poster.
  final bool video;

  /// Usernames who saw it (own stories).
  final List<String> viewers;

  DateTime get createdAt => sampleAgo(postedAgo);
  DateTime get expiresAt => createdAt.add(const Duration(hours: 24));
}

/// The stories. Six distinct faces in the tray: Kemi Aso-Ebi House (live ring,
/// first), the viewer, Sartoria Marchetti, Atelier Ifeoma, Obiageli and Akosua.
const List<SampleStoryItem> sampleStories = <SampleStoryItem>[
  SampleStoryItem(
    id: 'story-own-1',
    author: 'temi.adeyemi',
    still: 'kwabena-kente-dress',
    postedAgo: Duration(hours: 3),
    caption: 'Fitting tomorrow',
    viewers: <String>['obi.nnamdi', 'chinedu.ok', 'akosua.b'],
  ),
  SampleStoryItem(
    id: 'story-marchetti-1',
    author: 'sartoria.marchetti',
    still: 'marchetti-agbada-suit',
    postedAgo: Duration(hours: 2),
    caption: 'Agbada-inspired ceremonial jacket in cream wool and silk.',
    lookPostId: 'post-marchetti-agbada-suit',
  ),
  SampleStoryItem(
    id: 'story-marchetti-2',
    author: 'sartoria.marchetti',
    still: 'marchetti-groom',
    postedAgo: Duration(hours: 1),
    video: true,
    caption: 'Pearl-grey tuxedo for a groom from Como.',
    lookPostId: 'post-marchetti-groom',
  ),
  SampleStoryItem(
    id: 'story-ifeoma-1',
    author: 'atelier.ifeoma',
    still: 'ifeoma-lace-gown',
    postedAgo: Duration(hours: 6),
    caption: 'Fitting day',
    lookPostId: 'post-ifeoma-lace-gown',
  ),
  SampleStoryItem(
    id: 'story-obi-1',
    author: 'obi.nnamdi',
    still: 'ifeoma-aso-ebi-set',
    postedAgo: Duration(hours: 8),
    seen: true,
    caption: 'My aso ebi is ready',
  ),
  SampleStoryItem(
    id: 'story-akosua-1',
    author: 'akosua.b',
    still: 'ifeoma-red-gown',
    postedAgo: Duration(hours: 10),
    seen: true,
  ),
  SampleStoryItem(
    id: 'story-ad-1',
    author: 'kemi.asoebi',
    still: 'kemi-lace-asoebi',
    postedAgo: Duration(hours: 1),
    caption: 'Aso-ebi lace, cut to your measure',
    sponsoredCampaignId: 'cmp-kemi-aso-ebi',
  ),
];
