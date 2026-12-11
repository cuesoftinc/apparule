import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/badge.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

/// The Figma Avatar `designer verified` disc: an accent disc with a 2 px
/// keyline and a white check. The avatar and the marks by a name share it.
class VerifiedDisc extends StatelessWidget {
  const VerifiedDisc({required this.size, required this.glyph, super.key});

  final double size;
  final double glyph;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: colors.accentDefault,
        shape: BoxShape.circle,
        border: Border.all(color: colors.bgGround, width: 2),
      ),
      child: Icon(LucideIcons.check, size: glyph, color: colors.textOnAccent),
    );
  }
}

/// The marks by a name for a verified press or buyer account: the designer
/// verified disc, named Verified Press or Verified Buyer for a screen reader.
/// A press mark with [onPressedPress] opens the press profile.
class RoleVerifiedMarks extends StatelessWidget {
  const RoleVerifiedMarks({
    this.pressVerified = false,
    this.buyerVerified = false,
    this.onPressedPress,
    super.key,
  });

  final bool pressVerified;
  final bool buyerVerified;
  final VoidCallback? onPressedPress;

  @override
  Widget build(BuildContext context) {
    if (!pressVerified && !buyerVerified) return const SizedBox.shrink();
    final l10n = context.l10n;
    return Row(
      mainAxisSize: MainAxisSize.min,
      spacing: AppSpaceTokens.s4,
      children: <Widget>[
        if (pressVerified)
          _Mark(label: l10n.roleVerifiedPress, onPressed: onPressedPress),
        if (buyerVerified) _Mark(label: l10n.roleVerifiedBuyer),
      ],
    );
  }
}

class _Mark extends StatelessWidget {
  const _Mark({required this.label, this.onPressed});

  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    const disc = VerifiedDisc(size: 16, glyph: 9);
    if (onPressed == null) {
      return Semantics(container: true, label: label, child: disc);
    }
    return AppTapArea(
      onPressed: onPressed,
      radius: BorderRadius.circular(context.appRadii.full),
      semanticLabel: label,
      dim: false,
      builder: (context, state) => disc,
    );
  }
}

/// The labelled badge for a profile: Verified Press and Verified Buyer pills.
class RoleVerifiedPills extends StatelessWidget {
  const RoleVerifiedPills({
    this.pressVerified = false,
    this.buyerVerified = false,
    super.key,
  });

  final bool pressVerified;
  final bool buyerVerified;

  @override
  Widget build(BuildContext context) {
    if (!pressVerified && !buyerVerified) return const SizedBox.shrink();
    final l10n = context.l10n;
    return Wrap(
      spacing: AppSpaceTokens.s8,
      runSpacing: AppSpaceTokens.s8,
      children: <Widget>[
        if (pressVerified)
          AppBadge(label: l10n.roleVerifiedPress, kind: AppBadgeKind.fitsYou),
        if (buyerVerified)
          AppBadge(label: l10n.roleVerifiedBuyer, kind: AppBadgeKind.fitsYou),
      ],
    );
  }
}
