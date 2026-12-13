import 'package:flutter/foundation.dart';

/// Who a post is for (R120): the word the server tags a post with first.
enum PostAudience {
  women,
  men,
  unisex;

  /// The `style_tags` word and the API's `audience` value.
  String get word => name;

  static PostAudience? fromWord(Object? word) {
    for (final audience in values) {
      if (audience.word == word) return audience;
    }
    return null;
  }
}

/// The controlled words a post may be tagged with (`POST
/// /posts/tag-suggestions`): garment, occasion and fabric.
@immutable
class TagVocabulary {
  const TagVocabulary({
    required this.garment,
    required this.occasion,
    required this.fabric,
  });

  /// The API's vocabulary; the answer's own replaces it when it carries one.
  static const TagVocabulary standard = TagVocabulary(
    garment: <String>[
      'dress',
      'gown',
      'suit',
      'agbada',
      'kaftan',
      'skirt',
      'blouse',
      'trousers',
      'jacket',
      'coat',
      'jumpsuit',
      'top',
      'shirt',
      'two-piece',
      'headwear',
      'shoes',
      'bag',
      'accessories',
    ],
    occasion: <String>[
      'wedding',
      'bridal',
      'traditional',
      'evening',
      'casual',
      'office',
      'party',
    ],
    fabric: <String>[
      'ankara',
      'aso-oke',
      'lace',
      'silk',
      'denim',
      'leather',
      'cotton',
      'linen',
      'adire',
    ],
  );

  final List<String> garment;
  final List<String> occasion;
  final List<String> fabric;

  /// Every word, group by group.
  List<String> get all => <String>[...garment, ...occasion, ...fabric];

  @override
  bool operator ==(Object other) =>
      other is TagVocabulary &&
      listEquals(other.garment, garment) &&
      listEquals(other.occasion, occasion) &&
      listEquals(other.fabric, fabric);

  @override
  int get hashCode => Object.hash(
    Object.hashAll(garment),
    Object.hashAll(occasion),
    Object.hashAll(fabric),
  );
}

/// What `POST /posts/tag-suggestions` answers: the audience (null when the
/// model is off, slow or unsure) and up to six words from the vocabulary.
@immutable
class TagSuggestion {
  const TagSuggestion({
    this.audience,
    this.tags = const <String>[],
    this.vocabulary = TagVocabulary.standard,
  });

  /// No suggestion: the poster picks from the vocabulary.
  static const TagSuggestion none = TagSuggestion();

  final PostAudience? audience;
  final List<String> tags;
  final TagVocabulary vocabulary;

  @override
  bool operator ==(Object other) =>
      other is TagSuggestion &&
      other.audience == audience &&
      listEquals(other.tags, tags) &&
      other.vocabulary == vocabulary;

  @override
  int get hashCode => Object.hash(audience, Object.hashAll(tags), vocabulary);
}
