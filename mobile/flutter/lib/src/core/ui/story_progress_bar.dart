import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/radius_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:material_ui/material_ui.dart';

/// StoryProgressBar — the Figma `Story Progress Bar` (276:983): one segment
/// per item, filled linearly while an item plays (5 s a photo, the clip
/// length a video, SI-1). [current] is the playing segment, earlier ones
/// are full, later ones empty; [progress] is 0 to 1 within [current].
class StoryProgressBar extends StatelessWidget {
  const StoryProgressBar({
    required this.count,
    required this.current,
    this.progress = 0,
    super.key,
  });

  final int count;
  final int current;
  final double progress;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return Semantics(
      label: context.l10n.uiBStoryProgress(current + 1, count),
      excludeSemantics: true,
      child: SizedBox(
        height: 15,
        child: Row(
          children: <Widget>[
            for (var i = 0; i < count; i++) ...<Widget>[
              if (i > 0) const SizedBox(width: AppSpaceTokens.s4),
              Expanded(
                child: Container(
                  height: 2,
                  clipBehavior: Clip.antiAlias,
                  decoration: BoxDecoration(
                    color: colors.overlayMediaTrack,
                    borderRadius: BorderRadius.circular(AppRadiusTokens.full),
                  ),
                  child: FractionallySizedBox(
                    alignment: AlignmentDirectional.centerStart,
                    widthFactor: i < current
                        ? 1
                        : i == current
                        ? progress.clamp(0, 1)
                        : 0,
                    child: ColoredBox(color: colors.textOnMedia),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
