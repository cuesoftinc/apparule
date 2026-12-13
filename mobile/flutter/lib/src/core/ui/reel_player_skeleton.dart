import 'package:apparule/src/core/theme/tokens/layout_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/reel_player.dart';
import 'package:apparule/src/core/ui/skeleton.dart';
import 'package:material_ui/material_ui.dart';

/// ReelPlayerSkeleton — a Reel before it loads: the full-bleed player with
/// every block where [ReelPlayer] lands it (the action rail on the right,
/// the author row, two caption lines and the audio line above the floating
/// tab bar, the progress track), so nothing moves when the Reel arrives.
/// Sizes follow the loaded rows: the sound toggle's 48 slot, five 48 wide
/// rail actions with a glyph and a count and the ⋯ with a glyph only, a 44
/// author ring, a 20 caption line and an 18 audio line. [card] is the player
/// inside a window with a rail.
class ReelPlayerSkeleton extends StatelessWidget {
  const ReelPlayerSkeleton({this.card = false, super.key});

  final bool card;

  static const int _railActions = 5;

  @override
  Widget build(BuildContext context) {
    final bottom = card ? ReelPlayer.cardStackBottom : ReelPlayer.stackBottom;
    final trackBottom = card
        ? ReelPlayer.cardTrackBottom
        : ReelPlayer.trackBottom;
    return Stack(
      fit: StackFit.expand,
      children: <Widget>[
        PositionedDirectional(
          end: AppSpaceTokens.s8,
          bottom: bottom,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            spacing: AppSpaceTokens.s8,
            children: <Widget>[
              const Padding(
                padding: EdgeInsets.only(bottom: AppSpaceTokens.s4),
                child: SizedBox.square(
                  dimension: AppLayoutTokens.touchTarget,
                  child: Center(
                    child: Skeleton.block(width: 36, height: 36, round: true),
                  ),
                ),
              ),
              for (var i = 0; i < _railActions; i++) const _RailAction(),
              const _RailAction(count: false),
            ],
          ),
        ),
        PositionedDirectional(
          start: 0,
          end: 64,
          bottom: bottom,
          child: const Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: AppSpaceTokens.s8,
            children: <Widget>[
              Padding(
                padding: EdgeInsetsDirectional.only(
                  start: AppLayoutTokens.pageMargin,
                ),
                child: Skeleton.block(width: 220, height: 36, round: true),
              ),
              Padding(
                padding: EdgeInsetsDirectional.only(start: AppSpaceTokens.s14),
                child: Row(
                  children: <Widget>[
                    SizedBox.square(
                      dimension: 44,
                      child: Center(
                        child: Skeleton.block(
                          width: 24,
                          height: 24,
                          round: true,
                        ),
                      ),
                    ),
                    SizedBox(width: AppSpaceTokens.s12),
                    _Slot(height: 20, width: 100),
                    SizedBox(width: AppSpaceTokens.s12),
                    Skeleton.block(width: 88, height: 32, round: true),
                  ],
                ),
              ),
              Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: AppLayoutTokens.pageMargin,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    _Slot(height: 20, width: double.infinity),
                    _Slot(height: 20, width: 200),
                  ],
                ),
              ),
              Padding(
                padding: EdgeInsetsDirectional.only(
                  start: AppLayoutTokens.pageMargin,
                ),
                child: _Slot(height: 18, width: 140),
              ),
            ],
          ),
        ),
        Positioned(
          left: AppLayoutTokens.pageMargin,
          right: AppLayoutTokens.pageMargin,
          bottom: trackBottom,
          child: const Skeleton.block(
            width: double.infinity,
            height: 2,
            radius: 1,
          ),
        ),
      ],
    );
  }
}

/// One rail action: the 48 wide target with a 24 glyph and a count line.
class _RailAction extends StatelessWidget {
  const _RailAction({this.count = true});

  /// False for the ⋯, which has no count and keeps the 48 target.
  final bool count;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: AppLayoutTokens.touchTarget,
    height: count
        ? 10 + 24 + AppSpaceTokens.s2 + 16 + AppSpaceTokens.s4
        : AppLayoutTokens.touchTarget,
    child: Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Column(
        children: <Widget>[
          const Skeleton.block(width: 24, height: 24, round: true),
          if (count) ...const <Widget>[
            SizedBox(height: AppSpaceTokens.s2),
            SizedBox(
              height: 16,
              child: Center(child: Skeleton.block(width: 20, height: 10)),
            ),
          ],
        ],
      ),
    ),
  );
}

/// A text line of [height] with a [width] bone centred vertically in it.
class _Slot extends StatelessWidget {
  const _Slot({required this.height, required this.width});

  final double height;
  final double width;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: height,
    width: width,
    child: Align(
      alignment: AlignmentDirectional.centerStart,
      child: Skeleton.block(width: width, height: 12),
    ),
  );
}
