import 'package:apparule/src/core/ui/provider_auth_button.dart';
import 'package:material_ui/material_ui.dart';

/// GoogleAuthButton — "Continue with Google", the Figma set 83:887; web
/// sibling `GoogleAuthButton.tsx`. The chrome and states live in
/// `ProviderAuthButton`.
class GoogleAuthButton extends StatelessWidget {
  const GoogleAuthButton({
    required this.label,
    required this.onPressed,
    this.loading = false,
    super.key,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool loading;

  @override
  Widget build(BuildContext context) => ProviderAuthButton(
    label: label,
    markAsset: 'assets/images/google_g.svg',
    loading: loading,
    onPressed: onPressed,
  );
}
