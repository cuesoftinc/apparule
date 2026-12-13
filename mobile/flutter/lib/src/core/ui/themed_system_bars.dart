import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Status bar icons that read on the app's ground: dark icons in Light, light
/// icons in Dark. Screens over media (Reels, stories) set their own region
/// inside this one, and theirs wins while they are on screen.
class ThemedSystemBars extends StatelessWidget {
  const ThemedSystemBars({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: (dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark)
          .copyWith(statusBarColor: const Color(0x00000000)),
      child: child,
    );
  }
}
