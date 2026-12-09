import 'package:flutter/foundation.dart';

/// The measured regions the 3D body and the try-on callouts name.
enum BodyRegion { bust, chest, waist, hips }

/// Where one body view is drawn from: a served image URL per angle; null
/// draws the figure slot empty.
@immutable
class BodyRenders {
  const BodyRenders({this.front, this.side, this.back});

  /// No rendered views: the API stores none yet.
  static const BodyRenders none = BodyRenders();

  final String? front;
  final String? side;
  final String? back;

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

/// The person's fitted 3D body: a signed .glb URL and the key of the
/// measurement set it was built from.
@immutable
class Body3DModel {
  const Body3DModel({required this.url, required this.key});

  final String url;
  final String key;
}
