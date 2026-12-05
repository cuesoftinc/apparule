import 'package:flutter/painting.dart';

/// The social sample world's stills: a name to an asset map. People are
/// `avatars/<username>`; looks are `looks/<slug>`. Existing demo outfits
/// keep their `/demo/` form so the seeded designers read the same face.
const String _social = 'assets/seed/dev/social';

/// Every look still, by slug.
const List<String> sampleLookStills = <String>[
  'ivory-mermaid-gown',
  'embroidered-kaftan',
  'grand-boubou',
  'royal-agbada',
  'aso-ebi-set',
  'bridal-gown',
  'agbada-suit',
  'kente-dress',
  'evening-abaya',
  'lace-aso-ebi',
  'wax-couple',
  'red-gown',
  'wax-ensemble',
  'adire-kaftan',
];

/// The asset path of a person's own avatar. The seeded designers that
/// already front their published work keep that photo.
String sampleAvatarAsset(String username) => switch (username) {
  'tunde.o' => 'assets/seed/dev/demo/outfit-w15.jpg',
  'eniola.stitches' => 'assets/seed/dev/demo/outfit-w18.jpg',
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
