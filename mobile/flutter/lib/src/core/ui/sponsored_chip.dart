import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/language_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:material_ui/material_ui.dart';

/// SponsoredChip — the Figma `Sponsored Chip` (276:850): a 26 px glass pill
/// (megaphone, "Sponsored") in a 44 px hit area. Tapping opens Why am I
/// seeing this when [onPressed] is set. It never animates and never hides
/// (SI-6); every ad carries it.
class SponsoredChip extends StatelessWidget {
  const SponsoredChip({this.label, this.onPressed, super.key});

  final String? label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final radius = BorderRadius.circular(context.appRadii.full);
    final text = label ?? context.l10n.uiASponsored;
    final pill = Container(
      height: 26,
      padding: const EdgeInsets.symmetric(horizontal: AppSpaceTokens.s10),
      decoration: BoxDecoration(
        color: colors.glassPill,
        borderRadius: radius,
        border: Border.all(color: colors.glassRim),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(
            AppIcons.megaphone,
            size: AppIconTokens.micro,
            color: colors.textOnMedia,
          ),
          const SizedBox(width: AppSpaceTokens.s4),
          Text(
            text,
            maxLines: 1,
            style: context.appType.label.copyWith(color: colors.textOnMedia),
          ),
        ],
      ),
    );
    if (onPressed == null) {
      return Semantics(
        label: text,
        excludeSemantics: true,
        child: SizedBox(height: 44, child: Center(child: pill)),
      );
    }
    return AppTapArea(
      onPressed: onPressed,
      radius: radius,
      semanticLabel: text,
      builder: (context, state) =>
          SizedBox(height: 44, child: Center(widthFactor: 1, child: pill)),
    );
  }
}
