import 'package:flutter/painting.dart';

/// The social sample world's stills: a name to an asset map. People are
/// `avatars/<username>`; looks are `looks/<post key>`.
const String _social = 'assets/seed/dev/social';

/// Every look still, by post key of the local stack's seed.
const List<String> sampleLookStills = <String>[
  'adaora-blush-ballgown',
  'adaora-corset-gown',
  'adaora-ivory-mermaid',
  'adaora-lace-aso-ebi',
  'adaora-satin-slip',
  'adaora-velvet-cape',
  'aisha-abaya-crepe',
  'aisha-embroidered-kaftan',
  'aisha-linen-kaftan',
  'aisha-silk-abaya',
  'ifeoma-aso-ebi-set',
  'ifeoma-crepe-gown',
  'ifeoma-lace-gown',
  'ifeoma-red-gown',
  'ifeoma-silk-slip',
  'ifeoma-studio-day',
  'iyabo-agbada-royal',
  'iyabo-asooke-jacket',
  'iyabo-wedding-agbada',
  'kemi-bridal-gown',
  'kemi-engagement-set',
  'kemi-groomsmen',
  'kemi-lace-asoebi',
  'kemi-reception-dress',
  'kemi-showroom',
  'kwabena-kente-bomber',
  'kwabena-kente-dress',
  'kwabena-kente-shirt',
  'kwabena-kente-stole-closeup',
  'kwabena-kente-suit',
  'kwabena-kente-wedding',
  'marchetti-agbada-suit',
  'marchetti-bottega',
  'marchetti-cappotto',
  'marchetti-giacca-lino',
  'marchetti-groom',
  'marchetti-navy-suit',
  'ytc-ankara-bomber',
  'ytc-co-ord',
  'ytc-night-set',
  'ytc-tee-pack',
  'ytc-varsity',
];

/// The asset path of a person's own avatar. The seeded designers that
/// already front their published work keep that photo.
String sampleAvatarAsset(String username) => switch (username) {
  'iyabo.asooke' => 'assets/seed/dev/social/looks/iyabo-asooke-jacket.jpg',
  'aisha.garba.atelier' =>
    'assets/seed/dev/social/looks/aisha-linen-kaftan.jpg',
  _ => '$_social/avatars/$username.jpg',
};

/// The asset path of a look still.
String sampleLookAsset(String slug) => '$_social/looks/$slug.jpg';

/// The avatar of [username] as an image provider.
ImageProvider<Object> sampleAvatar(String username) =>
    AssetImage(sampleAvatarAsset(username));

/// The look still [slug] as an image provider.
ImageProvider<Object> sampleLook(String slug) =>
    AssetImage(sampleLookAsset(slug));
