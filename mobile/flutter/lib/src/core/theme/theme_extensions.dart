// One ThemeExtension per token group (mobile-implementation.md §7):
// color / spacing / radius / type, plus motion for the shared duration and
// easing tokens. Values come exclusively from the generated token classes
// under tokens/ (read from Figma file A) — never raw hexes.
import 'dart:ui' show lerpDouble;

import 'package:apparule/src/core/theme/tokens/color_tokens.dart';
import 'package:apparule/src/core/theme/tokens/motion_tokens.dart';
import 'package:apparule/src/core/theme/tokens/radius_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/theme/tokens/type_tokens.dart';
import 'package:material_ui/material_ui.dart';

/// Color tokens — one field per Figma variable of file A (Light and Dark use
/// the same names). Components read these names; the old-design names at the
/// bottom of the class are compatibility getters for screens not yet moved.
@immutable
class AppColors extends ThemeExtension<AppColors> {
  const AppColors({
    required this.bgGround,
    required this.bgSurface,
    required this.bgRaised,
    required this.lineHairline,
    required this.lineStrong,
    required this.textPrimary,
    required this.textSecondary,
    required this.textOnAccent,
    required this.textOnMedia,
    required this.accentDefault,
    required this.accentPressed,
    required this.accentTint,
    required this.stateFits,
    required this.stateFitsTint,
    required this.stateTight,
    required this.stateTightTint,
    required this.stateDanger,
    required this.focusRing,
    required this.overlayHover,
    required this.overlayPressed,
    required this.appleFill,
    required this.appleText,
    required this.appleStateLayer,
    required this.googleFill,
    required this.googleStroke,
    required this.googleText,
    required this.googleStateLayer,
    required this.garmentIndigo,
    required this.garmentRose,
    required this.garmentSage,
    required this.garmentIvory,
    required this.violetSoft,
    required this.stateLiveBadge,
    required this.textOnMediaSoft,
    required this.overlayScrim,
    required this.overlayScrimMid,
    required this.overlayScrimClear,
    required this.overlayMediaTrack,
    required this.glassBar,
    required this.glassPill,
    required this.glassRim,
    required this.glassTint,
    required this.glassEdge,
    required this.bgImmersive,
    required this.overlayShadow,
    required this.bgSurfaceClear,
    required this.mediaPill,
  });

  final Color bgGround;
  final Color bgSurface;
  final Color bgRaised;
  final Color lineHairline;
  final Color lineStrong;
  final Color textPrimary;
  final Color textSecondary;
  final Color textOnAccent;
  final Color textOnMedia;
  final Color accentDefault;
  final Color accentPressed;
  final Color accentTint;
  final Color stateFits;
  final Color stateFitsTint;
  final Color stateTight;
  final Color stateTightTint;
  final Color stateDanger;
  final Color focusRing;
  final Color overlayHover;
  final Color overlayPressed;
  final Color appleFill;
  final Color appleText;
  final Color appleStateLayer;
  final Color googleFill;
  final Color googleStroke;
  final Color googleText;
  final Color googleStateLayer;
  final Color garmentIndigo;
  final Color garmentRose;
  final Color garmentSage;
  final Color garmentIvory;
  final Color violetSoft;
  final Color stateLiveBadge;
  final Color textOnMediaSoft;
  final Color overlayScrim;
  final Color overlayScrimMid;
  final Color overlayScrimClear;
  final Color overlayMediaTrack;
  final Color glassBar;
  final Color glassPill;
  final Color glassRim;
  final Color glassTint;
  final Color glassEdge;
  final Color bgImmersive;
  final Color overlayShadow;
  final Color bgSurfaceClear;
  final Color mediaPill;

  static const AppColors light = AppColors(
    bgGround: AppColorTokensLight.bgGround,
    bgSurface: AppColorTokensLight.bgSurface,
    bgRaised: AppColorTokensLight.bgRaised,
    lineHairline: AppColorTokensLight.lineHairline,
    lineStrong: AppColorTokensLight.lineStrong,
    textPrimary: AppColorTokensLight.textPrimary,
    textSecondary: AppColorTokensLight.textSecondary,
    textOnAccent: AppColorTokensLight.textOnAccent,
    textOnMedia: AppColorTokensLight.textOnMedia,
    accentDefault: AppColorTokensLight.accentDefault,
    accentPressed: AppColorTokensLight.accentPressed,
    accentTint: AppColorTokensLight.accentTint,
    stateFits: AppColorTokensLight.stateFits,
    stateFitsTint: AppColorTokensLight.stateFitsTint,
    stateTight: AppColorTokensLight.stateTight,
    stateTightTint: AppColorTokensLight.stateTightTint,
    stateDanger: AppColorTokensLight.stateDanger,
    focusRing: AppColorTokensLight.focusRing,
    overlayHover: AppColorTokensLight.overlayHover,
    overlayPressed: AppColorTokensLight.overlayPressed,
    appleFill: AppColorTokensLight.appleFill,
    appleText: AppColorTokensLight.appleText,
    appleStateLayer: AppColorTokensLight.appleStateLayer,
    googleFill: AppColorTokensLight.googleFill,
    googleStroke: AppColorTokensLight.googleStroke,
    googleText: AppColorTokensLight.googleText,
    googleStateLayer: AppColorTokensLight.googleStateLayer,
    garmentIndigo: AppColorTokensLight.garmentIndigo,
    garmentRose: AppColorTokensLight.garmentRose,
    garmentSage: AppColorTokensLight.garmentSage,
    garmentIvory: AppColorTokensLight.garmentIvory,
    violetSoft: AppColorTokensLight.violetSoft,
    stateLiveBadge: AppColorTokensLight.stateLiveBadge,
    textOnMediaSoft: AppColorTokensLight.textOnMediaSoft,
    overlayScrim: AppColorTokensLight.overlayScrim,
    overlayScrimMid: AppColorTokensLight.overlayScrimMid,
    overlayScrimClear: AppColorTokensLight.overlayScrimClear,
    overlayMediaTrack: AppColorTokensLight.overlayMediaTrack,
    glassBar: AppColorTokensLight.glassBar,
    glassPill: AppColorTokensLight.glassPill,
    glassRim: AppColorTokensLight.glassRim,
    glassTint: AppColorTokensLight.glassTint,
    glassEdge: AppColorTokensLight.glassEdge,
    bgImmersive: AppColorTokensLight.bgImmersive,
    overlayShadow: AppColorTokensLight.overlayShadow,
    bgSurfaceClear: AppColorTokensLight.bgSurfaceClear,
    mediaPill: AppColorTokensLight.mediaPill,
  );

  static const AppColors dark = AppColors(
    bgGround: AppColorTokensDark.bgGround,
    bgSurface: AppColorTokensDark.bgSurface,
    bgRaised: AppColorTokensDark.bgRaised,
    lineHairline: AppColorTokensDark.lineHairline,
    lineStrong: AppColorTokensDark.lineStrong,
    textPrimary: AppColorTokensDark.textPrimary,
    textSecondary: AppColorTokensDark.textSecondary,
    textOnAccent: AppColorTokensDark.textOnAccent,
    textOnMedia: AppColorTokensDark.textOnMedia,
    accentDefault: AppColorTokensDark.accentDefault,
    accentPressed: AppColorTokensDark.accentPressed,
    accentTint: AppColorTokensDark.accentTint,
    stateFits: AppColorTokensDark.stateFits,
    stateFitsTint: AppColorTokensDark.stateFitsTint,
    stateTight: AppColorTokensDark.stateTight,
    stateTightTint: AppColorTokensDark.stateTightTint,
    stateDanger: AppColorTokensDark.stateDanger,
    focusRing: AppColorTokensDark.focusRing,
    overlayHover: AppColorTokensDark.overlayHover,
    overlayPressed: AppColorTokensDark.overlayPressed,
    appleFill: AppColorTokensDark.appleFill,
    appleText: AppColorTokensDark.appleText,
    appleStateLayer: AppColorTokensDark.appleStateLayer,
    googleFill: AppColorTokensDark.googleFill,
    googleStroke: AppColorTokensDark.googleStroke,
    googleText: AppColorTokensDark.googleText,
    googleStateLayer: AppColorTokensDark.googleStateLayer,
    garmentIndigo: AppColorTokensDark.garmentIndigo,
    garmentRose: AppColorTokensDark.garmentRose,
    garmentSage: AppColorTokensDark.garmentSage,
    garmentIvory: AppColorTokensDark.garmentIvory,
    violetSoft: AppColorTokensDark.violetSoft,
    stateLiveBadge: AppColorTokensDark.stateLiveBadge,
    textOnMediaSoft: AppColorTokensDark.textOnMediaSoft,
    overlayScrim: AppColorTokensDark.overlayScrim,
    overlayScrimMid: AppColorTokensDark.overlayScrimMid,
    overlayScrimClear: AppColorTokensDark.overlayScrimClear,
    overlayMediaTrack: AppColorTokensDark.overlayMediaTrack,
    glassBar: AppColorTokensDark.glassBar,
    glassPill: AppColorTokensDark.glassPill,
    glassRim: AppColorTokensDark.glassRim,
    glassTint: AppColorTokensDark.glassTint,
    glassEdge: AppColorTokensDark.glassEdge,
    bgImmersive: AppColorTokensDark.bgImmersive,
    overlayShadow: AppColorTokensDark.overlayShadow,
    bgSurfaceClear: AppColorTokensDark.bgSurfaceClear,
    mediaPill: AppColorTokensDark.mediaPill,
  );

  /// The token set for [brightness].
  static AppColors of(Brightness brightness) =>
      brightness == Brightness.dark ? dark : light;

  /// The type step of a window 600 wide or more (iPad, Android tablet):
  /// body 17 pt as the iPad HIG sets it, the other steps lifted with it.
  /// Display, bar title and the measure figure keep the phone size.
  static final AppTypography tablet = AppTypography(
    display: standard.display,
    title: _step(standard.title, 28, 34),
    heading: _step(standard.heading, 20, 24),
    barTitle: standard.barTitle,
    body: _step(standard.body, 17, 24),
    bodyStrong: _step(standard.bodyStrong, 17, 22),
    label: _step(standard.label, 13, 18),
    caption: _step(standard.caption, 13, 18),
    measureFigure: standard.measureFigure,
    button: _step(standard.button, 17, 22),
    name: _step(standard.name, 16, 22),
    count: _step(standard.count, 13, 18),
    countLarge: _step(standard.countLarge, 16, 22),
    price: _step(standard.price, 18, 22),
  );

  static TextStyle _step(TextStyle style, double size, double line) =>
      style.copyWith(fontSize: size, height: line / size);

  /// The narrowest window that takes [tablet].
  static const double tabletMinWidth = 600;

  // Compatibility names of the previous design. The gradient is gone: both
  // old accent stops are the one flat accent. Remove each getter once the
  // screens using it read the Figma names above.
  Color get bg => bgGround;
  Color get bgElev => bgSurface;
  Color get border => lineHairline;
  Color get text => textPrimary;
  Color get text2 => textSecondary;
  Color get text2Text => textSecondary;
  Color get accentStart => accentDefault;
  Color get accentEnd => accentDefault;
  Color get onAccent => textOnAccent;
  Color get link => accentPressed;
  Color get accentText => accentPressed;
  Color get like => accentDefault;
  Color get success => stateFits;
  Color get successText => stateFits;
  Color get warn => stateTight;
  Color get warnText => stateTight;
  Color get error => stateDanger;

  /// Flat accent expressed as a gradient so existing call sites render the
  /// one accent colour.
  LinearGradient get accentGradient =>
      LinearGradient(colors: <Color>[accentDefault, accentDefault]);

  @override
  AppColors copyWith({
    Color? bgGround,
    Color? bgSurface,
    Color? bgRaised,
    Color? lineHairline,
    Color? lineStrong,
    Color? textPrimary,
    Color? textSecondary,
    Color? textOnAccent,
    Color? textOnMedia,
    Color? accentDefault,
    Color? accentPressed,
    Color? accentTint,
    Color? stateFits,
    Color? stateFitsTint,
    Color? stateTight,
    Color? stateTightTint,
    Color? stateDanger,
    Color? focusRing,
    Color? overlayHover,
    Color? overlayPressed,
    Color? appleFill,
    Color? appleText,
    Color? appleStateLayer,
    Color? googleFill,
    Color? googleStroke,
    Color? googleText,
    Color? googleStateLayer,
    Color? garmentIndigo,
    Color? garmentRose,
    Color? garmentSage,
    Color? garmentIvory,
    Color? violetSoft,
    Color? stateLiveBadge,
    Color? textOnMediaSoft,
    Color? overlayScrim,
    Color? overlayScrimMid,
    Color? overlayScrimClear,
    Color? overlayMediaTrack,
    Color? glassBar,
    Color? glassPill,
    Color? glassRim,
    Color? glassTint,
    Color? glassEdge,
    Color? bgImmersive,
    Color? overlayShadow,
    Color? bgSurfaceClear,
    Color? mediaPill,
  }) {
    return AppColors(
      bgGround: bgGround ?? this.bgGround,
      bgSurface: bgSurface ?? this.bgSurface,
      bgRaised: bgRaised ?? this.bgRaised,
      lineHairline: lineHairline ?? this.lineHairline,
      lineStrong: lineStrong ?? this.lineStrong,
      textPrimary: textPrimary ?? this.textPrimary,
      textSecondary: textSecondary ?? this.textSecondary,
      textOnAccent: textOnAccent ?? this.textOnAccent,
      textOnMedia: textOnMedia ?? this.textOnMedia,
      accentDefault: accentDefault ?? this.accentDefault,
      accentPressed: accentPressed ?? this.accentPressed,
      accentTint: accentTint ?? this.accentTint,
      stateFits: stateFits ?? this.stateFits,
      stateFitsTint: stateFitsTint ?? this.stateFitsTint,
      stateTight: stateTight ?? this.stateTight,
      stateTightTint: stateTightTint ?? this.stateTightTint,
      stateDanger: stateDanger ?? this.stateDanger,
      focusRing: focusRing ?? this.focusRing,
      overlayHover: overlayHover ?? this.overlayHover,
      overlayPressed: overlayPressed ?? this.overlayPressed,
      appleFill: appleFill ?? this.appleFill,
      appleText: appleText ?? this.appleText,
      appleStateLayer: appleStateLayer ?? this.appleStateLayer,
      googleFill: googleFill ?? this.googleFill,
      googleStroke: googleStroke ?? this.googleStroke,
      googleText: googleText ?? this.googleText,
      googleStateLayer: googleStateLayer ?? this.googleStateLayer,
      garmentIndigo: garmentIndigo ?? this.garmentIndigo,
      garmentRose: garmentRose ?? this.garmentRose,
      garmentSage: garmentSage ?? this.garmentSage,
      garmentIvory: garmentIvory ?? this.garmentIvory,
      violetSoft: violetSoft ?? this.violetSoft,
      stateLiveBadge: stateLiveBadge ?? this.stateLiveBadge,
      textOnMediaSoft: textOnMediaSoft ?? this.textOnMediaSoft,
      overlayScrim: overlayScrim ?? this.overlayScrim,
      overlayScrimMid: overlayScrimMid ?? this.overlayScrimMid,
      overlayScrimClear: overlayScrimClear ?? this.overlayScrimClear,
      overlayMediaTrack: overlayMediaTrack ?? this.overlayMediaTrack,
      glassBar: glassBar ?? this.glassBar,
      glassPill: glassPill ?? this.glassPill,
      glassRim: glassRim ?? this.glassRim,
      glassTint: glassTint ?? this.glassTint,
      glassEdge: glassEdge ?? this.glassEdge,
      bgImmersive: bgImmersive ?? this.bgImmersive,
      overlayShadow: overlayShadow ?? this.overlayShadow,
      bgSurfaceClear: bgSurfaceClear ?? this.bgSurfaceClear,
      mediaPill: mediaPill ?? this.mediaPill,
    );
  }

  @override
  AppColors lerp(AppColors? other, double t) {
    if (other == null) return this;
    return AppColors(
      bgGround: Color.lerp(bgGround, other.bgGround, t)!,
      bgSurface: Color.lerp(bgSurface, other.bgSurface, t)!,
      bgRaised: Color.lerp(bgRaised, other.bgRaised, t)!,
      lineHairline: Color.lerp(lineHairline, other.lineHairline, t)!,
      lineStrong: Color.lerp(lineStrong, other.lineStrong, t)!,
      textPrimary: Color.lerp(textPrimary, other.textPrimary, t)!,
      textSecondary: Color.lerp(textSecondary, other.textSecondary, t)!,
      textOnAccent: Color.lerp(textOnAccent, other.textOnAccent, t)!,
      textOnMedia: Color.lerp(textOnMedia, other.textOnMedia, t)!,
      accentDefault: Color.lerp(accentDefault, other.accentDefault, t)!,
      accentPressed: Color.lerp(accentPressed, other.accentPressed, t)!,
      accentTint: Color.lerp(accentTint, other.accentTint, t)!,
      stateFits: Color.lerp(stateFits, other.stateFits, t)!,
      stateFitsTint: Color.lerp(stateFitsTint, other.stateFitsTint, t)!,
      stateTight: Color.lerp(stateTight, other.stateTight, t)!,
      stateTightTint: Color.lerp(stateTightTint, other.stateTightTint, t)!,
      stateDanger: Color.lerp(stateDanger, other.stateDanger, t)!,
      focusRing: Color.lerp(focusRing, other.focusRing, t)!,
      overlayHover: Color.lerp(overlayHover, other.overlayHover, t)!,
      overlayPressed: Color.lerp(overlayPressed, other.overlayPressed, t)!,
      appleFill: Color.lerp(appleFill, other.appleFill, t)!,
      appleText: Color.lerp(appleText, other.appleText, t)!,
      appleStateLayer: Color.lerp(appleStateLayer, other.appleStateLayer, t)!,
      googleFill: Color.lerp(googleFill, other.googleFill, t)!,
      googleStroke: Color.lerp(googleStroke, other.googleStroke, t)!,
      googleText: Color.lerp(googleText, other.googleText, t)!,
      googleStateLayer: Color.lerp(
        googleStateLayer,
        other.googleStateLayer,
        t,
      )!,
      garmentIndigo: Color.lerp(garmentIndigo, other.garmentIndigo, t)!,
      garmentRose: Color.lerp(garmentRose, other.garmentRose, t)!,
      garmentSage: Color.lerp(garmentSage, other.garmentSage, t)!,
      garmentIvory: Color.lerp(garmentIvory, other.garmentIvory, t)!,
      violetSoft: Color.lerp(violetSoft, other.violetSoft, t)!,
      stateLiveBadge: Color.lerp(stateLiveBadge, other.stateLiveBadge, t)!,
      textOnMediaSoft: Color.lerp(textOnMediaSoft, other.textOnMediaSoft, t)!,
      overlayScrim: Color.lerp(overlayScrim, other.overlayScrim, t)!,
      overlayScrimMid: Color.lerp(overlayScrimMid, other.overlayScrimMid, t)!,
      overlayScrimClear: Color.lerp(
        overlayScrimClear,
        other.overlayScrimClear,
        t,
      )!,
      overlayMediaTrack: Color.lerp(
        overlayMediaTrack,
        other.overlayMediaTrack,
        t,
      )!,
      glassBar: Color.lerp(glassBar, other.glassBar, t)!,
      glassPill: Color.lerp(glassPill, other.glassPill, t)!,
      glassRim: Color.lerp(glassRim, other.glassRim, t)!,
      glassTint: Color.lerp(glassTint, other.glassTint, t)!,
      glassEdge: Color.lerp(glassEdge, other.glassEdge, t)!,
      bgImmersive: Color.lerp(bgImmersive, other.bgImmersive, t)!,
      overlayShadow: Color.lerp(overlayShadow, other.overlayShadow, t)!,
      bgSurfaceClear: Color.lerp(bgSurfaceClear, other.bgSurfaceClear, t)!,
      mediaPill: Color.lerp(mediaPill, other.mediaPill, t)!,
    );
  }
}

/// Spacing tokens — the Figma space/N variables by pixel value, plus the
/// grid-unit names of the previous design (s1 = 4 px ... s16 = 64 px) that
/// existing screens read. New code reads [AppSpaceTokens] directly.
@immutable
class AppSpacing extends ThemeExtension<AppSpacing> {
  const AppSpacing({
    required this.s1,
    required this.s2,
    required this.s3,
    required this.s4,
    required this.s6,
    required this.s8,
    required this.s12,
    required this.s16,
  });

  final double s1;
  final double s2;
  final double s3;
  final double s4;
  final double s6;
  final double s8;
  final double s12;
  final double s16;

  static const AppSpacing standard = AppSpacing(
    s1: AppSpaceTokens.s4,
    s2: AppSpaceTokens.s8,
    s3: AppSpaceTokens.s12,
    s4: AppSpaceTokens.s16,
    s6: AppSpaceTokens.s24,
    s8: AppSpaceTokens.s32,
    // Off the Figma scale (max 40); kept for the screens that use them.
    s12: 48,
    s16: 64,
  );

  @override
  AppSpacing copyWith({
    double? s1,
    double? s2,
    double? s3,
    double? s4,
    double? s6,
    double? s8,
    double? s12,
    double? s16,
  }) {
    return AppSpacing(
      s1: s1 ?? this.s1,
      s2: s2 ?? this.s2,
      s3: s3 ?? this.s3,
      s4: s4 ?? this.s4,
      s6: s6 ?? this.s6,
      s8: s8 ?? this.s8,
      s12: s12 ?? this.s12,
      s16: s16 ?? this.s16,
    );
  }

  @override
  AppSpacing lerp(AppSpacing? other, double t) {
    if (other == null) return this;
    return AppSpacing(
      s1: lerpDouble(s1, other.s1, t)!,
      s2: lerpDouble(s2, other.s2, t)!,
      s3: lerpDouble(s3, other.s3, t)!,
      s4: lerpDouble(s4, other.s4, t)!,
      s6: lerpDouble(s6, other.s6, t)!,
      s8: lerpDouble(s8, other.s8, t)!,
      s12: lerpDouble(s12, other.s12, t)!,
      s16: lerpDouble(s16, other.s16, t)!,
    );
  }
}

/// Radius tokens — the Figma radius/* variables, plus the previous design's
/// `card` and `pill` names that existing screens read (card is the Figma
/// card radius, lg).
@immutable
class AppRadii extends ThemeExtension<AppRadii> {
  const AppRadii({
    required this.xs,
    required this.sm,
    required this.md,
    required this.lg,
    required this.xl,
    required this.xxl,
    required this.xxxl,
    required this.full,
  });

  final double xs;
  final double sm;
  final double md;
  final double lg;
  final double xl;
  final double xxl;
  final double xxxl;
  final double full;

  static const AppRadii standard = AppRadii(
    xs: AppRadiusTokens.xs,
    sm: AppRadiusTokens.sm,
    md: AppRadiusTokens.md,
    lg: AppRadiusTokens.lg,
    xl: AppRadiusTokens.xl,
    xxl: AppRadiusTokens.r2xl,
    xxxl: AppRadiusTokens.r3xl,
    full: AppRadiusTokens.full,
  );

  double get card => lg;
  double get pill => full;

  BorderRadius get cardRadius => BorderRadius.circular(card);
  BorderRadius get pillRadius => BorderRadius.circular(pill);

  @override
  AppRadii copyWith({
    double? xs,
    double? sm,
    double? md,
    double? lg,
    double? xl,
    double? xxl,
    double? xxxl,
    double? full,
  }) {
    return AppRadii(
      xs: xs ?? this.xs,
      sm: sm ?? this.sm,
      md: md ?? this.md,
      lg: lg ?? this.lg,
      xl: xl ?? this.xl,
      xxl: xxl ?? this.xxl,
      xxxl: xxxl ?? this.xxxl,
      full: full ?? this.full,
    );
  }

  @override
  AppRadii lerp(AppRadii? other, double t) {
    if (other == null) return this;
    return AppRadii(
      xs: lerpDouble(xs, other.xs, t)!,
      sm: lerpDouble(sm, other.sm, t)!,
      md: lerpDouble(md, other.md, t)!,
      lg: lerpDouble(lg, other.lg, t)!,
      xl: lerpDouble(xl, other.xl, t)!,
      xxl: lerpDouble(xxl, other.xxl, t)!,
      xxxl: lerpDouble(xxxl, other.xxxl, t)!,
      full: lerpDouble(full, other.full, t)!,
    );
  }
}

/// Type tokens — the Figma text styles (Space Grotesk and Plus Jakarta
/// Sans, letter spacing 0). Colours are applied by the consumer. The
/// previous design's names at the bottom are compatibility getters.
@immutable
class AppTypography extends ThemeExtension<AppTypography> {
  const AppTypography({
    required this.display,
    required this.title,
    required this.heading,
    required this.barTitle,
    required this.body,
    required this.bodyStrong,
    required this.label,
    required this.caption,
    required this.measureFigure,
    required this.button,
    required this.name,
    required this.count,
    required this.countLarge,
    required this.price,
  });

  final TextStyle display;
  final TextStyle title;
  final TextStyle heading;
  final TextStyle barTitle;
  final TextStyle body;
  final TextStyle bodyStrong;
  final TextStyle label;
  final TextStyle caption;
  final TextStyle measureFigure;
  final TextStyle button;
  final TextStyle name;
  final TextStyle count;
  final TextStyle countLarge;
  final TextStyle price;

  static const String displayFamily = 'Space Grotesk';
  static const String bodyFamily = 'Plus Jakarta Sans';

  static const AppTypography standard = AppTypography(
    display: AppTypeTokens.display,
    title: AppTypeTokens.title,
    heading: AppTypeTokens.heading,
    barTitle: AppTypeTokens.barTitle,
    body: AppTypeTokens.body,
    bodyStrong: AppTypeTokens.bodyStrong,
    label: AppTypeTokens.label,
    caption: AppTypeTokens.caption,
    measureFigure: AppTypeTokens.measureFigure,
    button: AppTypeTokens.button,
    name: AppTypeTokens.name,
    count: AppTypeTokens.count,
    countLarge: AppTypeTokens.countLarge,
    price: AppTypeTokens.price,
  );

  // Compatibility names of the previous design.
  TextStyle get display32Bold => display;
  TextStyle get title24Bold => title;
  TextStyle get title20SemiBold => heading;
  TextStyle get body16SemiBold => bodyStrong;
  TextStyle get body16 => body;
  TextStyle get body14 => body;
  TextStyle get caption13 => caption;
  TextStyle get micro12 => caption;

  @override
  AppTypography copyWith({
    TextStyle? display,
    TextStyle? title,
    TextStyle? heading,
    TextStyle? barTitle,
    TextStyle? body,
    TextStyle? bodyStrong,
    TextStyle? label,
    TextStyle? caption,
    TextStyle? measureFigure,
    TextStyle? button,
    TextStyle? name,
    TextStyle? count,
    TextStyle? countLarge,
    TextStyle? price,
  }) {
    return AppTypography(
      display: display ?? this.display,
      title: title ?? this.title,
      heading: heading ?? this.heading,
      barTitle: barTitle ?? this.barTitle,
      body: body ?? this.body,
      bodyStrong: bodyStrong ?? this.bodyStrong,
      label: label ?? this.label,
      caption: caption ?? this.caption,
      measureFigure: measureFigure ?? this.measureFigure,
      button: button ?? this.button,
      name: name ?? this.name,
      count: count ?? this.count,
      countLarge: countLarge ?? this.countLarge,
      price: price ?? this.price,
    );
  }

  @override
  AppTypography lerp(AppTypography? other, double t) {
    if (other == null) return this;
    return AppTypography(
      display: TextStyle.lerp(display, other.display, t)!,
      title: TextStyle.lerp(title, other.title, t)!,
      heading: TextStyle.lerp(heading, other.heading, t)!,
      barTitle: TextStyle.lerp(barTitle, other.barTitle, t)!,
      body: TextStyle.lerp(body, other.body, t)!,
      bodyStrong: TextStyle.lerp(bodyStrong, other.bodyStrong, t)!,
      label: TextStyle.lerp(label, other.label, t)!,
      caption: TextStyle.lerp(caption, other.caption, t)!,
      measureFigure: TextStyle.lerp(measureFigure, other.measureFigure, t)!,
      button: TextStyle.lerp(button, other.button, t)!,
      name: TextStyle.lerp(name, other.name, t)!,
      count: TextStyle.lerp(count, other.count, t)!,
      countLarge: TextStyle.lerp(countLarge, other.countLarge, t)!,
      price: TextStyle.lerp(price, other.price, t)!,
    );
  }
}

/// Motion tokens — shared durations from the Figma collection plus the
/// design.md §2 easing curves (curves are contract values, not Figma
/// variables — Figma has no easing-token type).
@immutable
class AppMotion extends ThemeExtension<AppMotion> {
  const AppMotion({
    required this.fast,
    required this.base,
    required this.entrance,
    required this.slow,
    required this.standardEasing,
    required this.exitEasing,
  });

  final Duration fast;
  final Duration base;
  final Duration entrance;
  final Duration slow;
  final Curve standardEasing;
  final Curve exitEasing;

  static const AppMotion standard = AppMotion(
    fast: AppDurationTokens.fast,
    base: AppDurationTokens.base,
    entrance: AppDurationTokens.entrance,
    slow: AppDurationTokens.slow,
    // cubic-bezier(0.2, 0, 0, 1) / cubic-bezier(0.4, 0, 1, 1) — design.md §2.
    standardEasing: Cubic(0.2, 0, 0, 1),
    exitEasing: Cubic(0.4, 0, 1, 1),
  );

  @override
  AppMotion copyWith({
    Duration? fast,
    Duration? base,
    Duration? entrance,
    Duration? slow,
    Curve? standardEasing,
    Curve? exitEasing,
  }) {
    return AppMotion(
      fast: fast ?? this.fast,
      base: base ?? this.base,
      entrance: entrance ?? this.entrance,
      slow: slow ?? this.slow,
      standardEasing: standardEasing ?? this.standardEasing,
      exitEasing: exitEasing ?? this.exitEasing,
    );
  }

  @override
  AppMotion lerp(AppMotion? other, double t) {
    if (other == null) return this;
    return t < 0.5 ? this : other;
  }
}
