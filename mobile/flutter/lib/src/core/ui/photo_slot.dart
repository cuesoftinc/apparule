import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:material_ui/material_ui.dart';

/// AppPhotoSlot — the Figma `Photo Slot` (76:601): a rounded media frame for
/// a photorealistic image (camera preview, 3D body render, try-on render,
/// look video poster, welcome hero). Shows [image] cover-fitted; without one
/// it shows the raised placeholder fill. [child] paints over the media
/// (badges, controls). Photos come from seeded or bundled assets until real
/// media exists.
class AppPhotoSlot extends StatelessWidget {
  const AppPhotoSlot({
    this.image,
    this.width,
    this.height = 360,
    this.radius,
    this.semanticLabel,
    this.child,
    super.key,
  });

  final ImageProvider? image;
  final double? width;
  final double? height;

  /// Corner radius; the lg token (16) when null.
  final double? radius;

  /// Accessible description of the picture; the slot is decorative when null.
  final String? semanticLabel;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final radii = theme.extension<AppRadii>()!;
    final borderRadius = BorderRadius.circular(radius ?? radii.lg);

    final slot = ClipRRect(
      borderRadius: borderRadius,
      child: SizedBox(
        width: width,
        height: height,
        child: Stack(
          fit: StackFit.expand,
          children: <Widget>[
            ColoredBox(color: colors.bgRaised),
            if (image != null)
              Image(
                image: image!,
                fit: BoxFit.cover,
                excludeFromSemantics: true,
              ),
            ?child,
          ],
        ),
      ),
    );
    if (semanticLabel == null) return slot;
    return Semantics(image: true, label: semanticLabel, child: slot);
  }
}
