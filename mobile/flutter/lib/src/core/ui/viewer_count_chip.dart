import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/language_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:material_ui/material_ui.dart';

/// ViewerCountChip — the Figma `Viewer Count Chip` (282:1539): a 24 px
/// overlay/scrim pill with an eye and the watching count, such as `1.2k`. The
/// count arrives formatted and always reads at least the live count.
class ViewerCountChip extends StatelessWidget {
  const ViewerCountChip({required this.count, super.key});

  final String count;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return Semantics(
      label: context.l10n.uiBWatching(count),
      excludeSemantics: true,
      child: Container(
        height: 24,
        padding: const EdgeInsets.symmetric(horizontal: AppSpaceTokens.s8),
        decoration: BoxDecoration(
          color: colors.overlayScrim,
          borderRadius: BorderRadius.circular(context.appRadii.full),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(
              AppIcons.eye,
              size: AppIconTokens.tiny,
              color: colors.textOnMedia,
            ),
            const SizedBox(width: AppSpaceTokens.s4),
            Text(
              count,
              style: context.appType.label.copyWith(color: colors.textOnMedia),
            ),
          ],
        ),
      ),
    );
  }
}
