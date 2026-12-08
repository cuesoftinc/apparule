import 'package:material_ui/material_ui.dart';

/// The Welcome hero photo (Figma `Hero`, 544:16243), cover-fitted from the
/// top. On a medium or expanded window the sign-in steps show it beside or
/// above their forms, so every step of sign-in shares the Welcome's picture.
class AuthHeroPhoto extends StatelessWidget {
  const AuthHeroPhoto({this.label, super.key});

  static const String asset = 'assets/images/welcome_hero.jpg';

  /// The photo's description; null keeps it out of the semantics tree (the
  /// form steps, where it only sets the scene).
  final String? label;

  @override
  Widget build(BuildContext context) {
    final image = Image.asset(
      asset,
      fit: BoxFit.cover,
      alignment: Alignment.topCenter,
      excludeFromSemantics: true,
    );
    final text = label;
    if (text == null) return image;
    return Semantics(image: true, label: text, child: image);
  }
}
