import 'package:apparule/src/core/theme/tokens/fixed_colors.dart';
import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/media_pill.dart';
import 'package:flutter/painting.dart';

/// The five first-run pages, in the landing's order (C36, Figma file A
/// Onboarding rows).
enum OnboardingPage {
  runway('assets/onboarding/runway.jpg', Alignment(0, -0.6)),
  feed('assets/onboarding/feed.jpg', Alignment(0, -0.8)),
  body('assets/onboarding/body.jpg', Alignment.topCenter),
  garment('assets/onboarding/garment.jpg', Alignment.center),
  designers('assets/onboarding/designers.jpg', Alignment(0, -0.4));

  const OnboardingPage(this.imageAsset, this.imageAlignment);

  /// The page's photo, bundled under assets/onboarding/ (the Figma frame's
  /// own photo).
  final String imageAsset;

  /// Where the cover fit anchors the photo so the head stays in frame; the
  /// Figma crop shows the photo's full height.
  final Alignment imageAlignment;

  bool get isLast => this == OnboardingPage.designers;

  /// The plain studio backdrop of a picture that shows whole in a wide
  /// media box (the 3D body), so it is never cut at the waist; null for a
  /// scene, which fills the box.
  Color? get wideBackdrop => switch (this) {
    OnboardingPage.body => AppFixedColors.onboardingBackdrop,
    _ => null,
  };

  /// The page's own copy.
  OnboardingCopy copy(AppLocalizations l10n) => switch (this) {
    OnboardingPage.runway => OnboardingCopy(
      eyebrow: l10n.onboardingRunwayEyebrow,
      title: l10n.onboardingRunwayTitle,
      body: l10n.onboardingRunwayBody,
    ),
    OnboardingPage.feed => OnboardingCopy(
      eyebrow: l10n.onboardingFeedEyebrow,
      title: l10n.onboardingFeedTitle,
      body: l10n.onboardingFeedBody,
    ),
    OnboardingPage.body => OnboardingCopy(
      eyebrow: l10n.onboardingBodyEyebrow,
      title: l10n.onboardingBodyTitle,
      body: l10n.onboardingBodyBody,
    ),
    OnboardingPage.garment => OnboardingCopy(
      eyebrow: l10n.onboardingGarmentEyebrow,
      title: l10n.onboardingGarmentTitle,
      body: l10n.onboardingGarmentBody,
    ),
    OnboardingPage.designers => OnboardingCopy(
      eyebrow: l10n.onboardingDesignersEyebrow,
      title: l10n.onboardingDesignersTitle,
      body: l10n.onboardingDesignersBody,
    ),
  };

  /// The Media Pill at the picture's bottom left: Fits You with a check, 3D
  /// Preview with sparkles, Made to Measure with a ruler; the Runway Walk
  /// page's is the controls of its clip (RunwayVideo) and the Designers page
  /// has none.
  AppMediaPill? pill(AppLocalizations l10n) => switch (this) {
    OnboardingPage.runway => null,
    OnboardingPage.feed => AppMediaPill(
      label: l10n.onboardingFeedBadge,
      icon: AppIcons.check,
    ),
    OnboardingPage.body => AppMediaPill(
      label: l10n.onboardingBodyBadge,
      icon: AppIcons.sparkles,
    ),
    OnboardingPage.garment => AppMediaPill(
      label: l10n.onboardingGarmentBadge,
      icon: AppIcons.ruler,
    ),
    OnboardingPage.designers => null,
  };
}

/// Eyebrow, title and body of one page.
class OnboardingCopy {
  const OnboardingCopy({
    required this.eyebrow,
    required this.title,
    required this.body,
  });

  final String eyebrow;
  final String title;
  final String body;
}
