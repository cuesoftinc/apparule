import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:material_ui/material_ui.dart';

/// DateDivider — the Figma `Date Divider` (278:1436): a centred pill such
/// as "Today" between message groups.
class DateDivider extends StatelessWidget {
  const DateDivider({required this.label, super.key});

  final String label;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return SizedBox(
      height: 44,
      child: Center(
        child: Container(
          height: 24,
          padding: const EdgeInsets.symmetric(horizontal: AppSpaceTokens.s12),
          decoration: BoxDecoration(
            color: colors.lineHairline.withValues(alpha: 0.6),
            borderRadius: BorderRadius.circular(context.appRadii.full),
          ),
          child: Center(
            widthFactor: 1,
            child: Text(
              label,
              style: context.appType.caption.copyWith(
                color: colors.textSecondary,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
