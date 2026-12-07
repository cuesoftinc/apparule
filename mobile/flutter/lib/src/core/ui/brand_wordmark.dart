import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:material_ui/material_ui.dart';

/// The Apparule wordmark — the Story mark takes the place of the leading
/// letter so the name reads as one word, "(a)pparule" (design.md §2).
/// Violet mark with Ink lettering in Light, Violet Dark with Mist lettering
/// in Dark; both are outlined paths, so no font loads. Sources:
/// assets/brand/src/wordmark-light.svg and wordmark-dark.svg.
class BrandWordmark extends StatelessWidget {
  const BrandWordmark({required this.height, this.semanticsLabel, super.key});

  /// Rendered height; the width follows the artwork's aspect ratio.
  final double height;

  /// Accessible name; defaults to the app title.
  final String? semanticsLabel;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return SvgPicture.asset(
      dark
          ? 'assets/brand/src/wordmark-dark.svg'
          : 'assets/brand/src/wordmark-light.svg',
      height: height,
      semanticsLabel: semanticsLabel ?? context.l10n.appTitle,
    );
  }
}
