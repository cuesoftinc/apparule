import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/ui/badge.dart';
import 'package:apparule/src/core/ui/media_frame.dart';
import 'package:apparule/src/core/ui/runway_tile.dart';
import 'package:material_ui/material_ui.dart';

/// The five first-run pages, in the landing's order (C36, Figma file A
/// Onboarding rows).
enum OnboardingPage {
  runway('assets/onboarding/runway.jpg'),
  feed('assets/onboarding/feed.jpg'),
  body('assets/onboarding/body.jpg'),
  garment('assets/onboarding/garment.jpg'),
  designers('assets/onboarding/designers.jpg');

  const OnboardingPage(this.imageAsset);

  /// The page's photo, bundled under assets/onboarding/.
  final String imageAsset;

  bool get isLast => this == OnboardingPage.designers;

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

  /// The page's picture, [height] tall: the Runway Tile on page 1, a Media
  /// Frame with a Fits You, 3D Preview or Made to Measure badge on pages 2
  /// to 4, and a bare Media Frame on page 5.
  Widget media(AppLocalizations l10n, {required double height}) {
    final image = AssetImage(imageAsset);
    return switch (this) {
      OnboardingPage.runway => SizedBox(
        height: height,
        child: AppRunwayTile(
          image: image,
          badgeLabel: l10n.onboardingRunwayBadge,
          duration: l10n.onboardingRunwayDuration,
        ),
      ),
      OnboardingPage.feed => AppMediaFrame(
        image: image,
        height: height,
        badgeLabel: l10n.onboardingFeedBadge,
        badgeKind: AppBadgeKind.fitsYou,
      ),
      OnboardingPage.body => AppMediaFrame(
        image: image,
        height: height,
        badgeLabel: l10n.onboardingBodyBadge,
        badgeKind: AppBadgeKind.preview3d,
      ),
      OnboardingPage.garment => AppMediaFrame(
        image: image,
        height: height,
        badgeLabel: l10n.onboardingGarmentBadge,
      ),
      OnboardingPage.designers => AppMediaFrame(image: image, height: height),
    };
  }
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
