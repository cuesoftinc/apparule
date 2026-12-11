import 'dart:ui' show Offset;

import 'package:flutter/foundation.dart';

/// The measured regions the 3D body and the try-on callouts name.
enum BodyRegion { bust, chest, waist, hips }

/// Where the measured rings meet the body's outline in one rendered view, as
/// shares of the picture (0 to 1 from its top left): the right-most visible
/// point of each ring, so a leader line ends on the ring. [aspect] is the
/// picture's width over its height.
@immutable
class BodyRingAnchors {
  const BodyRingAnchors({
    required this.aspect,
    required this.torso,
    required this.waist,
    required this.hips,
  });

  final double aspect;

  /// The bust (women's template) or chest (men's template) ring.
  final Offset torso;
  final Offset waist;
  final Offset hips;
}

/// Where one body view is drawn from: a served image URL per angle; null
/// draws the figure slot empty. The anchors, when the views carry them, say
/// where each ring sits in the picture.
@immutable
class BodyRenders {
  const BodyRenders({
    this.front,
    this.side,
    this.back,
    this.frontAnchors,
    this.sideAnchors,
    this.backAnchors,
  });

  /// No rendered views: the API stores none yet.
  static const BodyRenders none = BodyRenders();

  final String? front;
  final String? side;
  final String? back;
  final BodyRingAnchors? frontAnchors;
  final BodyRingAnchors? sideAnchors;
  final BodyRingAnchors? backAnchors;

  /// Whether no angle has a view to draw.
  bool get isEmpty => front == null && side == null && back == null;
}

/// The signed-in person's 3D body: the measurements read from their photos
/// and height, plus the views to draw. Canonical storage is centimetres.
@immutable
class BodyProfile {
  const BodyProfile({
    required this.heightCm,
    required this.torsoCm,
    required this.waistCm,
    required this.hipCm,
    required this.shoulderCm,
    required this.trouserLengthCm,
    this.torsoRegion = BodyRegion.bust,
    this.photoCount = 2,
    this.accuracyCm,
    this.renders = BodyRenders.none,
    this.modelUrl,
  });

  final double heightCm;

  /// The bust (women's template) or chest (men's template).
  final double torsoCm;
  final BodyRegion torsoRegion;
  final double waistCm;

  /// Every template measures the hip (C24), so every body has one.
  final double hipCm;
  final double shoulderCm;
  final double trouserLengthCm;

  /// How many photos the body was built from.
  final int photoCount;

  /// The published accuracy; null until one is measured, which hides the
  /// accuracy chip (the 3D body stays a preview).
  final double? accuracyCm;
  final BodyRenders renders;

  /// A .glb for the live viewer; null draws the rendered views only.
  final String? modelUrl;

  /// Whether the body has anything to draw: a rendered view or a model.
  bool get hasViews => !renders.isEmpty || modelUrl != null;

  /// The circumference at [region] in centimetres, or null when the body has
  /// no such region (a men's body has a chest, never a bust).
  double? measurementAt(BodyRegion region) {
    if (region == BodyRegion.waist) return waistCm;
    if (region == BodyRegion.hips) return hipCm;
    return region == torsoRegion ? torsoCm : null;
  }
}

/// The person's fitted 3D body: a signed .glb URL and the key of the build
/// (measurement set, sex and look). [sex] is the template the body is built
/// for (`women`, `men`, or `neutral` when none is set) and [look] the hair and
/// skin it wears.
@immutable
class Body3DModel {
  const Body3DModel({
    required this.url,
    required this.key,
    this.sex = 'neutral',
    this.look = BodyLook.neutral,
  });

  final String url;
  final String key;
  final String sex;
  final BodyLook look;
}

/// What the 3D body wears (`GET /api/v1/me/body`, `look`). [hair] is a style
/// id, [hairColour] a hair colour (a fabric for a hijab or head wrap) and
/// [skinTone] one of eight tones; [skinToneChosen] is false until the person
/// picks a tone, and the picker asks once.
@immutable
class BodyLook {
  const BodyLook({
    required this.hair,
    required this.hairColour,
    required this.skinTone,
    required this.skinToneChosen,
  });

  factory BodyLook.fromJson(Object? json) {
    if (json is! Map<String, dynamic>) return neutral;
    return BodyLook(
      hair: json['hair'] as String? ?? neutral.hair,
      hairColour: json['hair_colour'] as String? ?? neutral.hairColour,
      skinTone: json['skin_tone'] as String? ?? neutral.skinTone,
      skinToneChosen: json['skin_tone_chosen'] as bool? ?? false,
    );
  }

  /// The look of a body with no template and no choice yet.
  static const BodyLook neutral = BodyLook(
    hair: 'crop',
    hairColour: 'black',
    skinTone: 'medium',
    skinToneChosen: false,
  );

  final String hair;
  final String hairColour;
  final String skinTone;
  final bool skinToneChosen;

  /// A hijab or head wrap: its colour is a fabric, not a hair colour.
  bool get isWrap => bodyWraps.contains(hair);

  @override
  bool operator ==(Object other) =>
      other is BodyLook &&
      other.hair == hair &&
      other.hairColour == hairColour &&
      other.skinTone == skinTone &&
      other.skinToneChosen == skinToneChosen;

  @override
  int get hashCode => Object.hash(hair, hairColour, skinTone, skinToneChosen);
}

/// Hair styles the body can wear, as the API stores them.
const List<String> bodyHairStyles = <String>[
  'afro',
  'twists',
  'locs',
  'braids',
  'low_cut',
  'fade',
  'bald',
  'straight',
  'wavy',
  'bob',
  'side_part',
  'crop',
  'hijab',
  'head_wrap',
];

/// Cloth worn on the head.
const List<String> bodyWraps = <String>['hijab', 'head_wrap'];

/// Hair colours, and the fabrics of a hijab or head wrap, with the sRGB of
/// each as the 3D body is built.
const Map<String, int> bodyHairColours = <String, int>{
  'black': 0xFF14100E,
  'dark_brown': 0xFF2E1E16,
  'brown': 0xFF4E3422,
  'auburn': 0xFF68301C,
  'burgundy': 0xFF4A1622,
  'blonde': 0xFFB08852,
  'grey': 0xFF969492,
  'white': 0xFFDEDCD6,
};
const Map<String, int> bodyWrapColours = <String, int>{
  'ivory': 0xFFD6CEC0,
  'black': 0xFF222123,
  'navy': 0xFF263252,
  'sage': 0xFF84947C,
  'terracotta': 0xFFB0624C,
  'dusty_rose': 0xFFC49290,
};

/// The eight skin tones, light to deep.
const Map<String, int> bodySkinTones = <String, int>{
  'very_light': 0xFFEBC5B0,
  'light': 0xFFD2AB94,
  'light_medium': 0xFFB99279,
  'medium': 0xFF9C765C,
  'medium_deep': 0xFF825E44,
  'deep': 0xFF68462E,
  'very_deep': 0xFF51331D,
  'ebony': 0xFF3E2310,
};

/// One change to the look: only the fields set are saved.
@immutable
class BodyLookChange {
  const BodyLookChange({this.hair, this.hairColour, this.skinTone});

  final String? hair;
  final String? hairColour;
  final String? skinTone;

  Map<String, String> toJson() => <String, String>{
    'hair': ?hair,
    'hair_colour': ?hairColour,
    'skin_tone': ?skinTone,
  };
}
