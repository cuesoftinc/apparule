import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/badge.dart';
import 'package:apparule/src/core/ui/photo_slot.dart';
import 'package:material_ui/material_ui.dart';

/// AppMediaFrame — the Figma `Media Frame` (233:756): an [AppPhotoSlot] with a
/// badge at the bottom left, for onboarding pages. The badge never covers a
/// face: choose a photo whose subject sits clear of that corner. The Badge
/// instance takes any [AppBadgeKind] (the onboarding Feed page draws Fits
/// You, Body draws 3D Preview) and is hidden when [badgeLabel] is null (the
/// Designers page).
class AppMediaFrame extends StatelessWidget {
  const AppMediaFrame({
    this.badgeLabel,
    this.badgeKind = AppBadgeKind.neutral,
    this.image,
    this.width,
    this.height = 384,
    this.semanticLabel,
    super.key,
  });

  final String? badgeLabel;
  final AppBadgeKind badgeKind;
  final ImageProvider? image;
  final double? width;
  final double height;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    return AppPhotoSlot(
      image: image,
      width: width,
      height: height,
      semanticLabel: semanticLabel,
      child: badgeLabel == null
          ? null
          : Positioned(
              left: AppSpaceTokens.s12,
              bottom: AppSpaceTokens.s12,
              child: AppBadge(label: badgeLabel!, kind: badgeKind),
            ),
    );
  }
}
