import 'package:material_ui/material_ui.dart';

/// The Welcome hero photo (Figma `Hero`, 544:16243), cover-fitted from the
/// top. On a medium or expanded window the sign-in steps show it beside or
/// above their forms, so every step of sign-in shares the Welcome's picture.
/// A step outside sign-in names its own [asset], a picture of what the step
/// is about, never the Welcome's.
class AuthHeroPhoto extends StatelessWidget {
  const AuthHeroPhoto({
    this.label,
    this.asset = welcomeAsset,
    this.alignment = Alignment.topCenter,
    super.key,
  });

  static const String welcomeAsset = 'assets/images/welcome_hero.jpg';

  /// The photo's description; null keeps it out of the semantics tree (the
  /// form steps, where it only sets the scene).
  final String? label;

  /// The bundled photo; the Welcome's by default.
  final String asset;

  /// Where the cover fit anchors the photo.
  final Alignment alignment;

  @override
  Widget build(BuildContext context) {
    final image = Image.asset(
      asset,
      fit: BoxFit.cover,
      alignment: alignment,
      excludeFromSemantics: true,
    );
    final text = label;
    if (text == null) return image;
    return Semantics(image: true, label: text, child: image);
  }
}
