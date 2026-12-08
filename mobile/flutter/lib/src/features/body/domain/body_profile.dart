import 'package:flutter/foundation.dart';

/// The measured regions the 3D body and the try-on callouts name.
enum BodyRegion { bust, chest, waist, hips }

/// Where one body view is drawn from: a seed or served image URL per angle.
@immutable
class BodyRenders {
  const BodyRenders({this.front, this.side, this.back});

  /// The seeded stand-in set until the owner supplies his own photos (C35).
  static const BodyRenders seeded = BodyRenders(
    front: '/demo/body-render-front.jpg',
    side: '/demo/body-render-side.jpg',
    back: '/demo/body-render-back.jpg',
  );

  final String? front;
  final String? side;
  final String? back;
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
    this.renders = BodyRenders.seeded,
    this.modelUrl,
  });

  final double heightCm;

  /// The bust (women's template) or chest (men's template).
  final double torsoCm;
  final BodyRegion torsoRegion;
  final double waistCm;

  /// Null for a women's scan made before the template gained hip (C24): the
  /// body still builds, without the hips read-out.
  final double? hipCm;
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

  /// The circumference at [region] in centimetres, or null when the body has
  /// no such region (a men's body has a chest, never a bust).
  double? measurementAt(BodyRegion region) {
    if (region == BodyRegion.waist) return waistCm;
    if (region == BodyRegion.hips) return hipCm;
    return region == torsoRegion ? torsoCm : null;
  }
}
