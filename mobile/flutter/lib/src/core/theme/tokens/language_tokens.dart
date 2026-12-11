// GENERATED CODE — do not modify by hand.
//
// Source: design/tokens/apparule.tokens.json (glass, elevation, easing, icon, scroll), the one token
// source for Flutter and web (web: web/src/design/language.generated.css).
// Regenerate from mobile/flutter/ with: dart tool/gen_tokens.dart
import 'package:flutter/animation.dart';

/// Glass material: blur sigma, saturation, rim.
abstract final class AppGlassTokens {
  static const double blur = 24;
  static const double blurMedia = 30;
  static const double saturation = 1.8;
  static const double rimWidth = 1;
  static const double floatLift = 8;
}

/// Floating and resting shadows.
abstract final class AppElevationTokens {
  static const double floatY = 8;
  static const double floatBlur = 28;
  static const double floatSpread = -6;
  static const double floatAlpha = 0.18;
  static const double restY = 2;
  static const double restBlur = 8;
  static const double restAlpha = 0.08;
}

/// Icon sizes.
abstract final class AppIconTokens {
  static const double sm = 20;
  static const double md = 24;
  static const double lg = 28;
  static const double xl = 32;
}

/// Bar scroll behaviour: distances in dp, scale as a ratio, velocity in dp per second.
abstract final class AppScrollTokens {
  static const double hideDistance = 56;
  static const double revealDistance = 24;
  static const double shrinkDistance = 72;
  static const double shrinkScale = 0.8;
  static const double velocityMin = 120;
}

/// Motion curves, shared with the web `--ap-ease-*` variables.
abstract final class AppEasingTokens {
  static const Cubic standard = Cubic(0.2, 0, 0, 1);
  static const Cubic decelerate = Cubic(0, 0, 0, 1);
  static const Cubic exit = Cubic(0.4, 0, 1, 1);
  static const Cubic emphasized = Cubic(0.05, 0.7, 0.1, 1);
}
