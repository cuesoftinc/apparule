import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:material_ui/material_ui.dart';

/// MediaPill — the Figma `Media Pill` (544:4440): a glass pill with an
/// optional glyph and a label over media (view counts, "Original audio",
/// a viewer total). Not tappable; the tappable pills are the Look Tag chip
/// and the Sponsored chip.
class MediaPill extends StatelessWidget {
  const MediaPill({required this.label, this.icon, super.key});

  final String label;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return Container(
      height: 26,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        color: colors.glassPill,
        borderRadius: BorderRadius.circular(context.appRadii.full),
        border: Border.all(color: colors.glassRim),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          if (icon != null) ...<Widget>[
            Icon(icon, size: 14, color: colors.textOnMedia),
            const SizedBox(width: 4),
          ],
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: context.appType.label.copyWith(color: colors.textOnMedia),
            ),
          ),
        ],
      ),
    );
  }
}
