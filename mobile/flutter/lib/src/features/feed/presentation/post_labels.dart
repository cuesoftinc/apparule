import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/utils/money.dart';
import 'package:apparule/src/features/feed/domain/post.dart';

/// The price line of a look: its base price, or "On request".
String postPriceLabel(AppLocalizations l10n, Post post) =>
    post.basePriceCents == null
    ? l10n.feedPriceOnRequest
    : formatMoney(post.basePriceCents!, currency: post.currency);

/// The chip label of a post tag word (the audience words, then the
/// vocabulary of `POST /posts/tag-suggestions`); a word with no string reads
/// as the word, capitalised.
String postTagLabel(AppLocalizations l10n, String word) => switch (word) {
  'women' => l10n.composerAudienceWomen,
  'men' => l10n.composerAudienceMen,
  'unisex' => l10n.composerAudienceUnisex,
  'dress' => l10n.postTagDress,
  'gown' => l10n.postTagGown,
  'suit' => l10n.postTagSuit,
  'agbada' => l10n.postTagAgbada,
  'kaftan' => l10n.postTagKaftan,
  'skirt' => l10n.postTagSkirt,
  'blouse' => l10n.postTagBlouse,
  'trousers' => l10n.postTagTrousers,
  'jacket' => l10n.postTagJacket,
  'coat' => l10n.postTagCoat,
  'jumpsuit' => l10n.postTagJumpsuit,
  'top' => l10n.postTagTop,
  'shirt' => l10n.postTagShirt,
  'two-piece' => l10n.postTagTwoPiece,
  'headwear' => l10n.postTagHeadwear,
  'shoes' => l10n.postTagShoes,
  'bag' => l10n.postTagBag,
  'accessories' => l10n.postTagAccessories,
  'wedding' => l10n.postTagWedding,
  'bridal' => l10n.postTagBridal,
  'traditional' => l10n.postTagTraditional,
  'evening' => l10n.postTagEvening,
  'casual' => l10n.postTagCasual,
  'office' => l10n.postTagOffice,
  'party' => l10n.postTagParty,
  'ankara' => l10n.postTagAnkara,
  'aso-oke' => l10n.postTagAsoOke,
  'lace' => l10n.postTagLace,
  'silk' => l10n.postTagSilk,
  'denim' => l10n.postTagDenim,
  'leather' => l10n.postTagLeather,
  'cotton' => l10n.postTagCotton,
  'linen' => l10n.postTagLinen,
  'adire' => l10n.postTagAdire,
  _ => word.isEmpty ? word : '${word[0].toUpperCase()}${word.substring(1)}',
};
