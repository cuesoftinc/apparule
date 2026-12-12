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
  static const double micro = 12;
  static const double tiny = 14;
  static const double small = 16;
  static const double compact = 18;
  static const double sm = 20;
  static const double md = 24;
  static const double lg = 28;
  static const double xl = 32;
  static const double xxl = 40;
  static const double hero = 48;
  static const double tabIos = 24;
}

/// Bar scroll: distances in dp, scale a ratio, velocity in dp per second.
abstract final class AppScrollTokens {
  static const double hideDistance = 56;
  static const double revealDistance = 24;
  static const double shrinkTrigger = 30;
  static const double shrinkReturn = 54;
  static const double shrinkWidthScale = 0.84;
  static const double shrinkHeightScale = 0.84;
  static const double shrinkIconScale = 0.82;
  static const double shrinkPreroll = 0.17;
  static const double shrinkFlickSpeed = 800;
}

/// Motion curves, shared with the web `--ap-ease-*` variables.
abstract final class AppEasingTokens {
  static const Cubic standard = Cubic(0.2, 0, 0, 1);
  static const Cubic decelerate = Cubic(0, 0, 0, 1);
  static const Cubic exit = Cubic(0.4, 0, 1, 1);
  static const Cubic emphasized = Cubic(0.05, 0.7, 0.1, 1);
  static const Cubic snap = Cubic(0.25, 0.36, 0.5, 1.25);
}
