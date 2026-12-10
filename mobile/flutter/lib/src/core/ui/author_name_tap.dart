import 'package:apparule/src/core/theme/tokens/radius_tokens.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:flutter/widgets.dart';

/// An author's name that opens their profile, as the avatar beside it does;
/// with no handler the name stays plain text.
class AuthorNameTap extends StatelessWidget {
  const AuthorNameTap({
    required this.onPressed,
    required this.child,
    super.key,
  });

  final VoidCallback? onPressed;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (onPressed == null) return child;
    return AppTapArea(
      onPressed: onPressed,
      radius: BorderRadius.circular(AppRadiusTokens.xs),
      builder: (context, state) => child,
    );
  }
}
