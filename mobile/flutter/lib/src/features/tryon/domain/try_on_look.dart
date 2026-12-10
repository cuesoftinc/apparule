import 'package:apparule/src/features/body/domain/body_profile.dart';
import 'package:apparule/src/features/tryon/domain/garment_3d.dart';
import 'package:apparule/src/features/tryon/domain/try_on_render.dart';
import 'package:flutter/foundation.dart';

/// The garment colours the design binds to variables (Figma `garment/*`).
enum GarmentTone { indigo, rose, sage, ivory }

@immutable
class TryOnFabric {
  const TryOnFabric({required this.id, required this.name});

  final String id;
  final String name;
}

@immutable
class TryOnColour {
  const TryOnColour({required this.id, required this.name, required this.tone});

  final String id;

  /// "Indigo Mist": shown beside the swatches when this colour is chosen.
  final String name;
  final GarmentTone tone;
}

/// How far the garment goes round one body region: a body at or under
/// [garmentMaxCm] fits, a larger one is tight.
@immutable
class TryOnFitPoint {
  const TryOnFitPoint({required this.region, required this.garmentMaxCm});

  final BodyRegion region;
  final double garmentMaxCm;
}

enum FitVerdict { fits, tight }

/// [bodyCm] against the garment's room at that region.
FitVerdict fitFor(double bodyCm, double garmentMaxCm) =>
    bodyCm <= garmentMaxCm ? FitVerdict.fits : FitVerdict.tight;

/// One garment draped on the customer: who made it, what it is called, the
/// render, the options to choose and the made-to-measure terms.
@immutable
class TryOnLook {
  const TryOnLook({
    required this.id,
    required this.designer,
    required this.city,
    required this.title,
    required this.fabrics,
    required this.colours,
    required this.fitPoints,
    required this.sizeLabel,
    required this.sizeNote,
    required this.leadDays,
    this.priceCents,
    this.currency,
    this.renderUrl,
    this.savedFabricId,
    this.savedColourId,
    this.garment3d,
    this.render,
  });

  /// The post this look belongs to; the order request is made against it.
  final String id;
  final String designer;

  /// The designer's city; empty when the profile names none.
  final String city;
  final String title;

  /// The draped render; null until one is stored, which draws the figure
  /// slot empty.
  final String? renderUrl;
  final List<TryOnFabric> fabrics;
  final List<TryOnColour> colours;
  final List<TryOnFitPoint> fitPoints;

  /// "Size 12 · Custom Hips".
  final String sizeLabel;

  /// "Made to measure adds 1.0 in at the hips."
  final String sizeNote;

  /// Days to make it; 0 when the post names none.
  final int leadDays;

  /// The base price in minor units of [currency]; null when the post has
  /// none.
  final int? priceCents;
  final String? currency;

  /// The fabric and colour the customer saved for this look, if any.
  final String? savedFabricId;
  final String? savedColourId;

  /// The 3D garment, null until the API has started making one.
  final Garment3d? garment3d;

  /// The shopper's last photo-realistic picture of this look, null when none
  /// has been made.
  final TryOnRender? render;

  /// The fabric the order request starts from: the saved one while the look
  /// still offers it, else the first.
  String? get initialFabricId => fabrics.any((f) => f.id == savedFabricId)
      ? savedFabricId
      : fabrics.firstOrNull?.id;

  /// The colour the order request starts from, on the same rule.
  String? get initialColourId => colours.any((c) => c.id == savedColourId)
      ? savedColourId
      : colours.firstOrNull?.id;

  /// Whether the 3D garment is ready, which is when Try On is on.
  bool get isTryable => garment3d?.isReady ?? false;
}

/// One fit read-out: the customer's measurement at a region and whether the
/// look fits it.
@immutable
class TryOnReadout {
  const TryOnReadout({
    required this.region,
    required this.bodyCm,
    required this.fit,
  });

  final BodyRegion region;
  final double bodyCm;
  final FitVerdict fit;
}
