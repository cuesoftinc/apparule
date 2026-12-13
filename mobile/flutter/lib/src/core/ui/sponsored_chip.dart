import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/media_pill.dart';
import 'package:material_ui/material_ui.dart';

/// SponsoredChip — the Figma `Sponsored Chip` (276:850): a small media pill
/// (megaphone, "Sponsored") in a 44 px hit area. Tapping opens Why am I
/// seeing this when [onPressed] is set. It never animates and never hides
/// (SI-6); every ad carries it.
class SponsoredChip extends StatelessWidget {
  const SponsoredChip({this.label, this.onPressed, super.key});

  final String? label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final text = label ?? context.l10n.uiASponsored;
    final pill = AppMediaPill(
      label: text,
      icon: AppIcons.megaphone,
      size: AppPillSize.sm,
      onPressed: onPressed,
    );
    if (onPressed != null) return pill;
    return Semantics(
      label: text,
      excludeSemantics: true,
      child: SizedBox(height: 44, child: Center(child: pill)),
    );
  }
}
