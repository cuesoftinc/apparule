import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/duration_chip.dart';
import 'package:apparule/src/core/ui/sound_toggle.dart';
import 'package:apparule/src/core/ui/sponsored_chip.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:material_ui/material_ui.dart';

/// The Figma `Reel Card` State axis (277:2135).
enum ReelCardState { defaultState, playing, muted }

/// ReelCard — the media area of a Reel inline in the list feed (Figma
/// `Reel Card` 277:2135), used as the `media` of a Feed Post: a 4:5 frame
/// with the [video] slot (poster until it plays), the length chip, the
/// Sound Toggle, and the Sponsored chip when [sponsored]. Videos autoplay
/// muted in the feed. [error] shows the poster with "Tap to retry".
class ReelCard extends StatelessWidget {
  const ReelCard({
    required this.video,
    required this.duration,
    this.state = ReelCardState.defaultState,
    this.sponsored = false,
    this.error = false,
    this.retryLabel,
    this.onToggleSound,
    this.onRetry,
    this.onTap,
    this.onSponsored,
    super.key,
  });

  final Widget video;
  final Duration duration;
  final ReelCardState state;
  final bool sponsored;
  final bool error;
  final String? retryLabel;
  final VoidCallback? onToggleSound;
  final VoidCallback? onRetry;
  final VoidCallback? onTap;
  final VoidCallback? onSponsored;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return Stack(
      fit: StackFit.expand,
      children: <Widget>[
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: error ? null : onTap,
          child: video,
        ),
        if (error)
          Center(
            child: AppTapArea(
              onPressed: onRetry,
              radius: BorderRadius.circular(context.appRadii.full),
              semanticLabel: retryLabel ?? context.l10n.reelsVideoRetry,
              builder: (context, state) => Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpaceTokens.s16,
                  vertical: AppSpaceTokens.s8,
                ),
                decoration: BoxDecoration(
                  color: colors.glassPill,
                  borderRadius: BorderRadius.circular(context.appRadii.full),
                  border: Border.all(color: colors.glassRim),
                ),
                child: Text(
                  retryLabel ?? context.l10n.reelsVideoRetry,
                  style: context.appType.label.copyWith(
                    color: colors.textOnMedia,
                  ),
                ),
              ),
            ),
          )
        else ...<Widget>[
          PositionedDirectional(
            top: AppSpaceTokens.s12,
            end: AppSpaceTokens.s12,
            child: DurationChip(duration: duration),
          ),
          PositionedDirectional(
            end: AppSpaceTokens.s4,
            bottom: AppSpaceTokens.s4,
            child: SoundToggle(
              muted: state != ReelCardState.playing,
              onPressed: onToggleSound,
            ),
          ),
        ],
        if (sponsored)
          PositionedDirectional(
            start: AppSpaceTokens.s12,
            bottom: 0,
            child: SponsoredChip(onPressed: onSponsored),
          ),
      ],
    );
  }
}
