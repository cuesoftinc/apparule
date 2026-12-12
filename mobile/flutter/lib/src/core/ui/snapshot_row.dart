import 'package:apparule/src/core/theme/tokens/language_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:material_ui/material_ui.dart';

/// SnapshotRow — the Figma `Snapshot Row` (531:4343): one saved
/// measurement snapshot in the request and look flows. A radio mark, the
/// snapshot's name and date, and the key figure; Selected tints the row.
class SnapshotRow extends StatelessWidget {
  const SnapshotRow({
    required this.title,
    required this.subtitle,
    required this.selected,
    required this.onPressed,
    this.figure,
    super.key,
  });

  final String title;
  final String subtitle;
  final String? figure;
  final bool selected;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final type = context.appType;
    final radius = BorderRadius.circular(context.appRadii.md);
    return AppTapArea(
      onPressed: onPressed,
      radius: radius,
      semanticLabel: '$title, $subtitle',
      selected: selected,
      builder: (context, state) => Container(
        constraints: const BoxConstraints(minHeight: 64),
        padding: const EdgeInsets.symmetric(horizontal: AppSpaceTokens.s16),
        decoration: BoxDecoration(
          color: selected ? colors.accentTint : colors.bgSurface,
          borderRadius: radius,
          border: Border.all(
            color: selected ? colors.accentDefault : colors.lineHairline,
          ),
        ),
        child: Row(
          children: <Widget>[
            Container(
              width: 22,
              height: 22,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: selected ? colors.accentDefault : null,
                border: Border.all(
                  color: selected ? colors.accentDefault : colors.lineStrong,
                  width: 1.5,
                ),
              ),
              child: selected
                  ? Icon(
                      AppIcons.check,
                      size: AppIconTokens.tiny,
                      color: colors.textOnAccent,
                    )
                  : null,
            ),
            const SizedBox(width: AppSpaceTokens.s12),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: type.bodyStrong.copyWith(color: colors.textPrimary),
                  ),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: type.caption.copyWith(color: colors.textSecondary),
                  ),
                ],
              ),
            ),
            if (figure != null)
              Text(
                figure!,
                style: type.countLarge.copyWith(color: colors.textPrimary),
              ),
          ],
        ),
      ),
    );
  }
}
