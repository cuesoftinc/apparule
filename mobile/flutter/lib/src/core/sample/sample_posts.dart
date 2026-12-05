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

/// The hero post: the lace gown that Feed, Post Detail, Boost and the Look
/// Sheet all show with one set of counts.
const String sampleHeroPostId = 'post-ifeoma-lace-gown';

/// The posts: looks of the international seed's designers, each the same
/// photograph, caption and price as the post of that key in the local stack's
/// seed. One designer owns each item.
const List<SamplePost> samplePosts = <SamplePost>[
  SamplePost(
    id: 'post-ifeoma-lace-gown',
    designer: 'atelier.ifeoma',
    caption:
        'A-line lace gown with cathedral veil, finished for a '
        'Peckham-to-Lagos double wedding.',
    stills: <String>[
      'ifeoma-lace-gown',
      'ifeoma-red-gown',
      'ifeoma-crepe-gown',
    ],
    price: SamplePrice.gbp(185000),
    likes: 4700,
    commentCount: 86,
    reposts: 142,
    shares: 318,
    postedAgo: Duration(hours: 19),
    lookName: 'Lace Gown',
    fitsYou: true,
  ),
  SamplePost(
    id: 'post-marchetti-agbada-suit',
    designer: 'sartoria.marchetti',
    caption:
        'Una collaborazione con un cliente di Lagos: giacca da cerimonia '
        // ignore: avoid_escaping_inner_quotes, no straight ' in double quotes.
        'ispirata all\u0027agbada, in lana e seta.',
    stills: <String>['marchetti-agbada-suit'],
    price: SamplePrice.eur(320000),
    likes: 1800,
    commentCount: 24,
    reposts: 61,
    shares: 210,
    postedAgo: Duration(hours: 5),
    lookName: 'Agbada Suit',
    fitsYou: true,
  ),
  SamplePost(
    id: 'post-kemi-lace-asoebi',
    designer: 'kemi.asoebi',
    caption:
        'Aso-ebi season in Houston. Swiss lace in dusty teal, twelve cuts for '
        'twelve women, one bride.',
    stills: <String>['kemi-lace-asoebi', 'kemi-bridal-gown'],
    price: SamplePrice.usd(185000),
    likes: 2300,
    commentCount: 31,
    reposts: 74,
    shares: 150,
    postedAgo: Duration(hours: 28),
    lookName: 'Lace Aso-Ebi Set',
  ),
  SamplePost(
    id: 'post-adaora-ivory-mermaid',
    designer: 'maisonadaora',
    caption:
        'Ivory crepe mermaid with a hand-beaded illusion back, finished for a '
        'Victoria Island ceremony last Saturday.',
    stills: <String>['adaora-ivory-mermaid'],
    price: SamplePrice.ngn(245000000),
    likes: 960,
    commentCount: 12,
    reposts: 18,
    shares: 44,
    postedAgo: Duration(days: 2),
    lookName: 'Ivory Mermaid Gown',
  ),
  SamplePost(
    id: 'post-kwabena-kente-dress',
    designer: 'kente.kwabena',
    caption:
        'Fitted kente dress with a flared hem. Strips woven in gold and deep '
        'red, joined by hand so the pattern lines up at every seam.',
    stills: <String>['kwabena-kente-dress'],
    price: SamplePrice.ghs(280000),
    likes: 740,
    commentCount: 9,
    reposts: 11,
    shares: 29,
    postedAgo: Duration(days: 3),
    lookName: 'Kente Dress',
  ),
  SamplePost(
    id: 'post-iyabo-agbada-royal',
    designer: 'iyabo.asooke',
    caption:
        'Royal blue agbada with hand embroidery across the chest and a '
        'matching fila.',
    stills: <String>['iyabo-agbada-royal'],
    price: SamplePrice.ngn(52000000),
    likes: 410,
    commentCount: 6,
    reposts: 5,
    shares: 12,
    postedAgo: Duration(days: 4),
    lookName: 'Royal Agbada',
  ),
  SamplePost(
    id: 'post-ytc-ankara-bomber',
    designer: 'yabathreadclub',
    caption:
        'Ankara bomber, reversible. One side is the wild print, the other is '
        'plain black for when you dey rest.',
    stills: <String>['ytc-ankara-bomber', 'ytc-co-ord'],
    price: SamplePrice.ngn(9500000),
    likes: 1200,
    commentCount: 15,
    reposts: 33,
    shares: 70,
    postedAgo: Duration(days: 5),
    lookName: 'Ankara Bomber',
  ),
  SamplePost(
    id: 'post-aisha-abaya-crepe',
    designer: 'aisha.garba.atelier',
    caption: 'Black crepe abaya with a bell sleeve and a back button detail.',
    stills: <String>['aisha-abaya-crepe'],
    price: SamplePrice.ngn(9500000),
    likes: 330,
    commentCount: 5,
    reposts: 4,
    shares: 9,
    postedAgo: Duration(days: 6),
    lookName: 'Crepe Abaya',
  ),
  SamplePost(
    id: 'post-ifeoma-silk-slip',
    designer: 'atelier.ifeoma',
    caption:
        'Silk slip in champagne with a long bias cut, made to pair with a '
        'tailored coat.',
    stills: <String>['ifeoma-silk-slip'],
    price: SamplePrice.gbp(59000),
    likes: 2100,
    commentCount: 18,
    reposts: 47,
    shares: 88,
    postedAgo: Duration(days: 7),
    lookName: 'Silk Slip',
  ),
  SamplePost(
    id: 'post-marchetti-groom',
    designer: 'sartoria.marchetti',
    caption:
        'Smoking grigio perla per uno sposo di Como. Revers a scialle, '
        'pantalone con banda di seta.',
    stills: <String>['marchetti-groom'],
    price: SamplePrice.eur(290000),
    likes: 880,
    commentCount: 11,
    reposts: 20,
    shares: 36,
    postedAgo: Duration(days: 8),
    lookName: 'Grey Tuxedo',
  ),
];

/// The Reels. Comments on a Reel differ from the comments on its post.
const List<SampleReel> sampleReels = <SampleReel>[
  SampleReel(
    id: 'reel-ifeoma-studio',
    designer: 'atelier.ifeoma',
    caption:
        'Studio day, from the first pin to the last hem, every seam cut and '
        'fitted to measure with video fittings for brides worldwide',
    poster: 'ifeoma-studio-day',
    durationMs: 24000,
    likes: 18400,
    commentCount: 342,
    reposts: 1200,
    shares: 906,
    saves: 4700,
    views: 210000,
    postedAgo: Duration(hours: 9),
    lookPostId: 'post-ifeoma-lace-gown',
  ),
  SampleReel(
    id: 'reel-kemi-showroom',
    designer: 'kemi.asoebi',
    caption: 'Sunday at the boutique, three brides waiting',
    poster: 'kemi-showroom',
    durationMs: 41000,
    likes: 9100,
    commentCount: 120,
    reposts: 410,
    shares: 300,
    saves: 2100,
    views: 98000,
    postedAgo: Duration(hours: 30),
    lookPostId: 'post-kemi-lace-asoebi',
  ),
  SampleReel(
    id: 'reel-marchetti-bottega',
    designer: 'sartoria.marchetti',
    caption: 'The workbench: chalk, shears and forty-two hours',
    poster: 'marchetti-bottega',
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
    id: 'reel-adaora-mermaid',
    designer: 'maisonadaora',
    caption: 'Beading the illusion back by hand',
    poster: 'adaora-ivory-mermaid',
    durationMs: 18000,
    likes: 2900,
    commentCount: 40,
    reposts: 66,
    shares: 51,
    saves: 1300,
    views: 30000,
    postedAgo: Duration(days: 3),
    lookPostId: 'post-adaora-ivory-mermaid',
  ),
  SampleReel(
    id: 'reel-ytc-bomber',
    designer: 'yabathreadclub',
    caption: 'Heavy cotton, boxy cut, one bomber',
    poster: 'ytc-ankara-bomber',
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
    id: 'reel-kwabena-weave',
    designer: 'kente.kwabena',
    caption: 'One strip a day on the loom',
    poster: 'kwabena-kente-stole-closeup',
    durationMs: 52000,
    likes: 1800,
    commentCount: 22,
    reposts: 35,
    shares: 28,
    saves: 720,
    views: 19000,
    postedAgo: Duration(days: 5),
    lookPostId: 'post-kwabena-kente-dress',
  ),
  SampleReel(
    id: 'reel-iyabo-agbada',
    designer: 'iyabo.asooke',
    caption: 'Royal blue, gold thread, the sleeve detail',
    poster: 'iyabo-agbada-royal',
    durationMs: 15000,
    likes: 900,
    commentCount: 10,
    reposts: 14,
    shares: 12,
    saves: 380,
    views: 9000,
    postedAgo: Duration(days: 6),
    lookPostId: 'post-iyabo-agbada-royal',
  ),
  SampleReel(
    id: 'reel-aisha-abaya',
    designer: 'aisha.garba.atelier',
    caption: 'Silk abaya in motion',
    poster: 'aisha-silk-abaya',
    durationMs: 21000,
    likes: 700,
    commentCount: 8,
    reposts: 9,
    shares: 8,
    saves: 910,
    views: 7000,
    postedAgo: Duration(days: 7),
    lookPostId: 'post-aisha-abaya-crepe',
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
  'obi.nnamdi',
  'chinedu.ok',
  'lerato.dlm',
  'akosua.b',
  'brian.otieno',
  'marcus.bellamy',
  'temi.adeyemi',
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
