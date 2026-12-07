import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:material_ui/material_ui.dart';

/// The standalone Apparule mark, the ring-a without lettering (Figma Logo
/// set 150:2407, kind Mark): Violet in Light, Violet Dark in Dark, both
/// outlined paths. Used on the boot frame and wherever the mark stands
/// alone; the lettered lockup is `BrandWordmark`.
class BrandMark extends StatelessWidget {
  const BrandMark({required this.size, this.semanticsLabel, super.key});

  /// Rendered width and height.
  final double size;

  /// Accessible name; defaults to the app title.
  final String? semanticsLabel;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return SvgPicture.asset(
      dark ? 'assets/brand/src/mark-dark.svg' : 'assets/brand/src/mark.svg',
      width: size,
      height: size,
      semanticsLabel: semanticsLabel ?? context.l10n.appTitle,
    );
  }
}
