import 'package:apparule/src/core/sample/sample_clock.dart';
import 'package:apparule/src/core/sample/sample_people.dart';
import 'package:apparule/src/core/sample/sample_prices.dart';

/// A look posted to the feed. Counts are the same on Feed, Post Detail, the
/// Look Sheet and Boost; [commentCount] equals the length of
/// [sampleCommentsFor].
class SamplePost {
  const SamplePost({
    required this.id,
    required this.designer,
    required this.caption,
    required this.stills,
    required this.price,
    required this.likes,
    required this.commentCount,
    required this.reposts,
    required this.shares,
    required this.postedAgo,
    this.lookName,
    this.fitsYou = false,
  });

  final String id;

  /// Username of the one designer who owns the item.
  final String designer;
  final String caption;

  /// Look still slugs; more than one is a carousel.
  final List<String> stills;
  final SamplePrice price;
  final int likes;
  final int commentCount;
  final int reposts;
  final int shares;
  final Duration postedAgo;
  final String? lookName;
  final bool fitsYou;

  DateTime get createdAt => sampleAgo(postedAgo);
}

/// A Reel. [durationMs] is 3 to 90 seconds; video is bundled later, the
/// fake plays the poster.
class SampleReel {
  const SampleReel({
    required this.id,
    required this.designer,
    required this.caption,
    required this.poster,
    required this.durationMs,
    required this.likes,
    required this.commentCount,
    required this.reposts,
    required this.shares,
    required this.postedAgo,
    this.lookPostId,
    this.views = 0,
    this.saves = 0,
  });

  final String id;
  final String designer;
  final String caption;
  final String poster;
  final int durationMs;
  final int likes;
  final int commentCount;
  final int reposts;
  final int shares;
  final int views;
  final int saves;
  final Duration postedAgo;

  /// The post whose look this Reel shows, for the look tag and price.
  final String? lookPostId;

  DateTime get createdAt => sampleAgo(postedAgo);
}

/// One comment.
class SampleComment {
  const SampleComment({
    required this.id,
    required this.author,
    required this.text,
    required this.ageMinutes,
    this.likes = 0,
    this.parentId,
  });

  final String id;
  final String author;
  final String text;
  final int ageMinutes;
  final int likes;
  final String? parentId;

  DateTime get createdAt => sampleAgo(Duration(minutes: ageMinutes));
}

/// The hero post: the strapless Ankara dress that Feed, Post Detail,
/// Boost and the Look Sheet all show with one set of counts.
const String sampleHeroPostId = 'post-zainab-strapless';

/// The posts. Ankara Suit is Kola Studio's everywhere (one designer per
/// item).
const List<SamplePost> samplePosts = <SamplePost>[
  SamplePost(
    id: sampleHeroPostId,
    designer: 'atelier.zainab',
    caption:
        'Strapless Ankara dress, cut to your measure and ready in three weeks.',
    stills: <String>['ivory-mermaid-gown', 'bridal-gown', 'red-gown'],
    price: SamplePrice.gbp(72000),
    likes: 4700,
    commentCount: 86,
    reposts: 142,
    shares: 318,
    postedAgo: Duration(hours: 19),
    lookName: 'Strapless Ankara Dress',
    fitsYou: true,
  ),
  SamplePost(
    id: 'post-kola-ankara-suit',
    designer: 'kola.studio',
    caption:
        'Kola Studio bespoke tailoring, cut to your measure and ready in two '
        'weeks.',
    stills: <String>['agbada-suit'],
    price: SamplePrice.ngn(14200000),
    likes: 1800,
    commentCount: 24,
    reposts: 61,
    shares: 210,
    postedAgo: Duration(hours: 5),
    lookName: 'Ankara Suit',
    fitsYou: true,
  ),
  SamplePost(
    id: 'post-ade-aso-oke',
    designer: 'house.of.ade',
    caption: 'Aso oke, hand woven in Iseyin and sewn to your measure.',
    stills: <String>['royal-agbada', 'grand-boubou'],
    price: SamplePrice.usd(8500),
    likes: 2300,
    commentCount: 31,
    reposts: 74,
    shares: 150,
    postedAgo: Duration(hours: 28),
    lookName: 'Aso Oke Agbada',
  ),
  SamplePost(
    id: 'post-amara-maxi',
    designer: 'amara.designs',
    caption: 'Ankara maxi skirt set. Pick your fabric, we cut it to you.',
    stills: <String>['wax-ensemble'],
    price: SamplePrice.ngn(4500000),
    likes: 960,
    commentCount: 12,
    reposts: 18,
    shares: 44,
    postedAgo: Duration(days: 2),
    lookName: 'Ankara Maxi Skirt Set',
  ),
  SamplePost(
    id: 'post-aso-kente',
    designer: 'house.of.aso',
    caption: 'Kente dress, finished by hand with a full lining.',
    stills: <String>['kente-dress'],
    price: SamplePrice.ngn(15000000),
    likes: 740,
    commentCount: 9,
    reposts: 11,
    shares: 29,
    postedAgo: Duration(days: 3),
    lookName: 'Kente Dress',
  ),
  SamplePost(
    id: 'post-tunde-senator',
    designer: 'tunde.o',
    caption: 'Senator suit, sharp lines, ready in ten days.',
    stills: <String>['adire-kaftan'],
    price: SamplePrice.ngn(2200000),
    likes: 410,
    commentCount: 6,
    reposts: 5,
    shares: 12,
    postedAgo: Duration(days: 4),
    lookName: 'Senator Suit',
  ),
  SamplePost(
    id: 'post-bisi-lace',
    designer: 'maisonbisi',
    caption: 'Lace aso ebi set for the wedding season.',
    stills: <String>['lace-aso-ebi', 'aso-ebi-set'],
    price: SamplePrice.ngn(6200000),
    likes: 1200,
    commentCount: 15,
    reposts: 33,
    shares: 70,
    postedAgo: Duration(days: 5),
    lookName: 'Lace Aso Ebi Set',
  ),
  SamplePost(
    id: 'post-eniola-abaya',
    designer: 'eniola.stitches',
    caption: 'Evening abaya for the Abuja season.',
    stills: <String>['evening-abaya'],
    price: SamplePrice.ngn(3800000),
    likes: 330,
    commentCount: 5,
    reposts: 4,
    shares: 9,
    postedAgo: Duration(days: 6),
    lookName: 'Evening Abaya',
  ),
  SamplePost(
    id: 'post-zainab-boubou',
    designer: 'atelier.zainab',
    caption: 'Grand boubou with hand embroidery.',
    stills: <String>['embroidered-kaftan'],
    price: SamplePrice.gbp(9500),
    likes: 2100,
    commentCount: 18,
    reposts: 47,
    shares: 88,
    postedAgo: Duration(days: 7),
    lookName: 'Embroidered Kaftan',
  ),
  SamplePost(
    id: 'post-kola-wax-couple',
    designer: 'kola.studio',
    caption: 'Matching sets for two, one fitting.',
    stills: <String>['wax-couple'],
    price: SamplePrice.ngn(21000000),
    likes: 880,
    commentCount: 11,
    reposts: 20,
    shares: 36,
    postedAgo: Duration(days: 8),
    lookName: 'Matching Set',
  ),
];

/// The Reels. Comments on a Reel differ from the comments on its post.
const List<SampleReel> sampleReels = <SampleReel>[
  SampleReel(
    id: 'reel-zainab-ankara-street',
    designer: 'atelier.zainab',
    caption:
        'Walking the Ankara look from sketch to street, every seam cut and '
        'fitted to measure in our Lagos studio',
    poster: 'agbada-suit',
    durationMs: 24000,
    likes: 18400,
    commentCount: 342,
    reposts: 1200,
    shares: 906,
    saves: 4700,
    views: 210000,
    postedAgo: Duration(hours: 9),
    lookPostId: 'post-kola-ankara-suit',
  ),
  SampleReel(
    id: 'reel-ade-aso-oke',
    designer: 'house.of.ade',
    caption: 'Aso oke on the loom, then on the runway',
    poster: 'royal-agbada',
    durationMs: 41000,
    likes: 9100,
    commentCount: 120,
    reposts: 410,
    shares: 300,
    saves: 2100,
    views: 98000,
    postedAgo: Duration(hours: 30),
    lookPostId: 'post-ade-aso-oke',
  ),
  SampleReel(
    id: 'reel-kola-fitting',
    designer: 'kola.studio',
    caption: 'Fitting day, start to finish',
    poster: 'wax-couple',
    durationMs: 33000,
    likes: 5200,
    commentCount: 64,
    reposts: 150,
    shares: 120,
    saves: 860,
    views: 54000,
    postedAgo: Duration(days: 2),
  ),
  SampleReel(
    id: 'reel-amara-fabric',
    designer: 'amara.designs',
    caption: 'Choosing fabric for the maxi set',
    poster: 'wax-ensemble',
    durationMs: 18000,
    likes: 2900,
    commentCount: 40,
    reposts: 66,
    shares: 51,
    saves: 1300,
    views: 30000,
    postedAgo: Duration(days: 3),
    lookPostId: 'post-amara-maxi',
  ),
  SampleReel(
    id: 'reel-bisi-lace',
    designer: 'maisonbisi',
    caption: 'Lace cutting, one hand one cut',
    poster: 'lace-aso-ebi',
    durationMs: 27000,
    likes: 3300,
    commentCount: 44,
    reposts: 80,
    shares: 60,
    saves: 540,
    views: 36000,
    postedAgo: Duration(days: 4),
  ),
  SampleReel(
    id: 'reel-aso-kente',
    designer: 'house.of.aso',
    caption: 'Kente, the long way round',
    poster: 'kente-dress',
    durationMs: 52000,
    likes: 1800,
    commentCount: 22,
    reposts: 35,
    shares: 28,
    saves: 720,
    views: 19000,
    postedAgo: Duration(days: 5),
    lookPostId: 'post-aso-kente',
  ),
  SampleReel(
    id: 'reel-tunde-senator',
    designer: 'tunde.o',
    caption: 'Senator suit, the sleeve detail',
    poster: 'adire-kaftan',
    durationMs: 15000,
    likes: 900,
    commentCount: 10,
    reposts: 14,
    shares: 12,
    saves: 380,
    views: 9000,
    postedAgo: Duration(days: 6),
    lookPostId: 'post-tunde-senator',
  ),
  SampleReel(
    id: 'reel-eniola-abaya',
    designer: 'eniola.stitches',
    caption: 'Evening abaya in motion',
    poster: 'evening-abaya',
    durationMs: 21000,
    likes: 700,
    commentCount: 8,
    reposts: 9,
    shares: 8,
    saves: 910,
    views: 7000,
    postedAgo: Duration(days: 7),
    lookPostId: 'post-eniola-abaya',
  ),
];

const List<String> _feedComments = <String>[
  'The colour is unreal',
  'Can you do it in ivory?',
  'How long for delivery to Abuja?',
  'This is the one for my sister’s wedding',
  'The lining detail, wow',
  'Do you cut for tall frames?',
  'Booked my fitting already',
  'Stunning work again',
  'What fabric is this?',
  'Love the structure at the waist',
];

const List<String> _reelComments = <String>[
  'The way it moves',
  'Reel of the week',
  'More fitting days please',
  'That sleeve!',
  'Saved for later',
  'Is the audio original?',
  'Tell us the fabric name',
  'Take my money',
];

/// Cast members who comment, in a fixed order (never the designer).
const List<String> _commenters = <String>[
  'nneka.obi',
  'chidi.okafor',
  'femi',
  'tolu.adeyemi',
  'emeka.eze',
  'tunde.bello',
  'kiki.adeyemi',
];

List<SampleComment> _generate(
  String prefix,
  int count,
  List<String> pool,
  String authorOfPost,
) {
  return <SampleComment>[
    for (var i = 0; i < count; i++)
      SampleComment(
        id: '$prefix-c$i',
        author: i == 3 ? authorOfPost : _commenters[i % _commenters.length],
        text:
            '${pool[i % pool.length]}${i >= pool.length ? ' (${i + 1})' : ''}',
        ageMinutes: 20 + i * 11,
        likes: (count - i) % 9,
        parentId: i == 4 ? '$prefix-c3' : null,
      ),
  ];
}

/// The comments of post [postId]; the length equals the post's
/// `commentCount` (the count equals list invariant).
List<SampleComment> sampleCommentsFor(String postId) {
  final post = samplePosts.firstWhere((p) => p.id == postId);
  return _generate(postId, post.commentCount, _feedComments, post.designer);
}

/// The comments of Reel [reelId]; different text from any post's.
List<SampleComment> sampleReelCommentsFor(String reelId) {
  final reel = sampleReels.firstWhere((r) => r.id == reelId);
  return _generate(reelId, reel.commentCount, _reelComments, reel.designer);
}

/// The owner person of a post.
SamplePerson sampleAuthorOf(SamplePost post) => sampleOf(post.designer);
