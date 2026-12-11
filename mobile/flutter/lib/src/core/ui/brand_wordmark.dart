import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/ui/brand_mark.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:material_ui/material_ui.dart';

/// The Figma Logo set (150:2407) lockups: [display] is the bold outlined
/// wordmark of sign-in and onboarding; [app] is the lighter in-app lockup of
/// the Home header (Kind App Wordmark, 99 x 26).
enum BrandWordmarkKind { display, app }

// The App Wordmark artwork box and its parts, in Figma px at height 26.
const double _kAppHeight = 26;
const double _kAppWidth = 99;
const double _kAppMarkSize = 17.6;
const double _kAppMarkTop = 6.3;
const double _kAppLettersLeft = 18.7;
const double _kAppFontSize = 22;
const double _kAppLetterSpacing = -0.3;

/// The Apparule wordmark — the Story mark takes the place of the leading
/// letter so the name reads as one word, "(a)pparule" (design.md §2).
/// [BrandWordmarkKind.display] is Violet mark with Ink lettering in Light,
/// Violet Dark with Mist lettering in Dark, outlined paths so no font loads
/// (assets/brand/src/wordmark-light.svg and wordmark-dark.svg).
/// [BrandWordmarkKind.app] is the ring-a at 17.6 px beside "pparule" in
/// Space Grotesk Regular 22 with -0.3 tracking, Ink lettering (C44).
class BrandWordmark extends StatelessWidget {
  const BrandWordmark({
    required this.height,
    this.kind = BrandWordmarkKind.display,
    this.semanticsLabel,
    super.key,
  });

  /// Rendered height; the width follows the artwork's aspect ratio.
  final double height;
  final BrandWordmarkKind kind;

  /// Accessible name; defaults to the app title.
  final String? semanticsLabel;

  @override
  Widget build(BuildContext context) {
    final label = semanticsLabel ?? context.l10n.appTitle;
    if (kind == BrandWordmarkKind.app) {
      return _AppWordmark(height: height, label: label);
    }
    final dark = Theme.of(context).brightness == Brightness.dark;
    return SvgPicture.asset(
      dark
          ? 'assets/brand/src/wordmark-dark.svg'
          : 'assets/brand/src/wordmark-light.svg',
      height: height,
      semanticsLabel: label,
    );
  }
}

class _AppWordmark extends StatelessWidget {
  const _AppWordmark({required this.height, required this.label});

  final double height;
  final String label;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).extension<AppColors>()!;
    final scale = height / _kAppHeight;
    return Semantics(
      label: label,
      image: true,
      excludeSemantics: true,
      child: SizedBox(
        width: _kAppWidth * scale,
        height: height,
        child: Stack(
          clipBehavior: Clip.none,
          children: <Widget>[
            Positioned(
              left: 0,
              top: _kAppMarkTop * scale,
              child: BrandMark(size: _kAppMarkSize * scale),
            ),
            Positioned(
              left: _kAppLettersLeft * scale,
              top: 0,
              child: Text(
                'pparule',
                maxLines: 1,
                softWrap: false,
                textScaler: TextScaler.noScaling,
                style: TextStyle(
                  fontFamily: AppTypography.displayFamily,
                  fontWeight: FontWeight.w400,
                  fontSize: _kAppFontSize * scale,
                  height: _kAppHeight / _kAppFontSize,
                  letterSpacing: _kAppLetterSpacing * scale,
                  color: colors.textPrimary,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
