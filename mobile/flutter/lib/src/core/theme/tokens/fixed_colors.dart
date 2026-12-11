import 'dart:ui' show Color;

/// Colours that do not change with the theme, named by purpose. Everything
/// here is either drawn on photos, video or canvases (which stay dark or
/// white in both themes), a shadow, or fixed brand art. Screens and parts
/// read these names; a bare colour literal anywhere else fails the build.
abstract final class AppFixedColors {
  /// Camera, story and photo grounds.
  static const Color mediaBlack = Color(0xFF000000);

  /// Text and glyphs drawn straight on media.
  static const Color mediaWhite = Color(0xFFFFFFFF);

  /// Media pill face (Figma media/pill, 65% ink) and its rim (20% white).
  static const Color mediaPillFill = Color(0xA60E1220);
  static const Color mediaPillRim = Color(0x33FFFFFF);

  /// The scrim behind a bottom sheet or modal.
  static const Color modalDim = Color(0x5C000000);

  /// Shadows: under a glyph on media, a lifted sheet, a floating chip.
  static const Color shadowGlyph = Color(0x66000000);
  static const Color shadowSheet = Color(0x1F000000);
  static const Color shadowChip = Color(0x40000000);

  /// Top fade that keeps bar glyphs legible over media.
  static const Color scrimTop = Color(0x66000000);
  static const Color scrimTopClear = Color(0x00000000);

  /// The skeleton shimmer's highlight and an unloaded image's wash.
  static const Color skeletonSheen = Color(0x14FFFFFF);
  static const Color imageWash = Color(0x14000000);

  /// Dark ink that stays dark in both themes (on a white call to action, on
  /// a light chat bubble over a stream, the sketch pen).
  static const Color darkInk = Color(0xFF1E2433);

  /// The sketch canvas paper.
  static const Color paper = Color(0xFFFFFFFF);

  /// Dark chip drawn on a photo (stays dark in both themes).
  static const Color onMediaScrim = Color(0xCC111111);

  /// The splash mark's shimmer, by value (violet 45 percent lighter).
  static const Color splashShimmerLight = Color(0xFFC4BCF8);
  static const Color splashShimmerDark = Color(0xFFECE8FC);

  /// The wide-window backdrop behind the onboarding body picture.
  static const Color onboardingBackdrop = Color(0xFFBEBDBB);

  /// Fully clear.
  static const Color clear = Color(0x00000000);
}
