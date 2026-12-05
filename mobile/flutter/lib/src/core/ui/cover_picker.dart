import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:material_ui/material_ui.dart';

/// CoverPicker — the Figma `Cover Picker` (277:1187): a row of candidate
/// frames for the Reel cover with the chosen one outlined in accent.
class CoverPicker extends StatelessWidget {
  const CoverPicker({
    required this.frames,
    required this.selected,
    required this.onSelect,
    this.label = 'Cover',
    super.key,
  });

  final List<ImageProvider<Object>?> frames;
  final int selected;
  final ValueChanged<int> onSelect;
  final String label;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return SizedBox(
      height: 112,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            label,
            style: context.appType.bodyStrong.copyWith(
              color: colors.textPrimary,
            ),
          ),
          const SizedBox(height: AppSpaceTokens.s8),
          Expanded(
            child: Row(
              children: <Widget>[
                for (var i = 0; i < frames.length; i++) ...<Widget>[
                  if (i > 0) const SizedBox(width: AppSpaceTokens.s8),
                  Expanded(
                    child: AppTapArea(
                      onPressed: () => onSelect(i),
                      radius: BorderRadius.circular(context.appRadii.sm),
                      semanticLabel: '$label ${i + 1}',
                      selected: i == selected,
                      builder: (context, state) => DecoratedBox(
                        position: DecorationPosition.foreground,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(
                            context.appRadii.sm,
                          ),
                          border: i == selected
                              ? Border.all(
                                  color: colors.accentDefault,
                                  width: 2,
                                )
                              : null,
                        ),
                        child: AppPhoto(
                          image: frames[i],
                          radius: context.appRadii.sm,
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
