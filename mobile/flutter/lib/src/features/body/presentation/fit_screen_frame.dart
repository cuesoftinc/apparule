import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:material_ui/material_ui.dart';

/// The page both fit screens (Your Body, Try On) draw on: the ground colour,
/// the header, the content, then the bottom action pinned to the bottom edge
/// (Figma `Spacer` then `Actions` and `Order Bar`). Short content scrolls.
class FitScreenFrame extends StatelessWidget {
  const FitScreenFrame({
    required this.header,
    required this.children,
    this.bottom,
    super.key,
  });

  final Widget header;
  final List<Widget> children;

  /// The bottom bar's content (a button or the order row); 20 px sides.
  final Widget? bottom;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).extension<AppColors>()!;
    return Scaffold(
      backgroundColor: context.pageGround,
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            header,
            Expanded(
              child: CustomScrollView(
                slivers: <Widget>[
                  SliverFillRemaining(
                    hasScrollBody: false,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        ...children,
                        const Spacer(),
                        if (bottom != null)
                          Padding(
                            padding: const EdgeInsets.fromLTRB(
                              AppSpaceTokens.s20,
                              AppSpaceTokens.s8,
                              AppSpaceTokens.s20,
                              AppSpaceTokens.s4,
                            ),
                            child: bottom,
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The 12 px gap above the stage and the 20 px side padding; a canvas wider
/// than the screen scales down to fit.
class FitStageBlock extends StatelessWidget {
  const FitStageBlock({
    required this.child,
    this.alignment = Alignment.center,
    super.key,
  });

  final Widget child;

  /// Where a canvas narrower than the room sits; the iPad panes draw it at
  /// the left, 20 in.
  final Alignment alignment;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpaceTokens.s20,
        AppSpaceTokens.s12,
        AppSpaceTokens.s20,
        0,
      ),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: alignment,
        child: child,
      ),
    );
  }
}

/// A loading placeholder block: the raised fill, no motion, laid out where
/// the loaded part goes.
class FitBone extends StatelessWidget {
  const FitBone({required this.height, this.width, this.radius = 8, super.key});

  final double height;
  final double? width;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).extension<AppColors>()!;
    return SizedBox(
      width: width,
      height: height,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: colors.bgRaised,
          borderRadius: BorderRadius.circular(radius),
        ),
      ),
    );
  }
}

/// A message with one action, for the states the design is silent on
/// (nothing to show yet, or a failed load). Same ground, type and button as
/// the loaded screen.
class FitStateMessage extends StatelessWidget {
  const FitStateMessage({
    required this.line,
    required this.ctaLabel,
    required this.onCta,
    super.key,
  });

  final String line;
  final String ctaLabel;
  final VoidCallback onCta;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final typography = theme.extension<AppTypography>()!;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpaceTokens.s20,
        AppSpaceTokens.s40,
        AppSpaceTokens.s20,
        0,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            line,
            style: typography.body.copyWith(color: colors.textSecondary),
          ),
          const SizedBox(height: AppSpaceTokens.s16),
          Align(
            alignment: Alignment.centerLeft,
            child: Button(label: ctaLabel, onPressed: onCta),
          ),
        ],
      ),
    );
  }
}
