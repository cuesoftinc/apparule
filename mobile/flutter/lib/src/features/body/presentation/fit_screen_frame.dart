import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/skeleton.dart';
import 'package:flutter/rendering.dart' show RenderFittedBox;
import 'package:material_ui/material_ui.dart';

/// The page both fit screens (Your Body, Try On) draw on: the ground colour,
/// the header, the content, then the bottom action pinned to the bottom edge
/// (Figma `Spacer` then `Actions` and `Order Bar`), or on an iPad window
/// directly under the content, so a tall pane has no band of ground between
/// them (C84). Short content scrolls.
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
    final inline = !context.windowClass.isCompact;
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
                        if (!inline) const Spacer(),
                        if (bottom != null)
                          Padding(
                            padding: EdgeInsets.fromLTRB(
                              AppSpaceTokens.s20,
                              inline ? AppSpaceTokens.s20 : AppSpaceTokens.s8,
                              AppSpaceTokens.s20,
                              AppSpaceTokens.s4,
                            ),
                            child: bottom,
                          ),
                        if (inline) const Spacer(),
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
  final AlignmentGeometry alignment;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpaceTokens.s20,
        AppSpaceTokens.s12,
        AppSpaceTokens.s20,
        0,
      ),
      // An iPad window: the canvas grows to the pane's width (up to 60% of
      // the window's height), never the phone card in a wide pane (C84).
      child: context.windowClass.isCompact
          ? FittedBox(fit: BoxFit.scaleDown, alignment: alignment, child: child)
          : ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(context).height * 0.6,
              ),
              child: _GrowingFittedBox(alignment: alignment, child: child),
            ),
    );
  }
}

/// A [FittedBox] that reports its scaled height to intrinsic passes, so the
/// frame's fill-remaining sliver sizes a grown stage without overflow.
class _GrowingFittedBox extends FittedBox {
  const _GrowingFittedBox({required super.alignment, required super.child});

  @override
  RenderFittedBox createRenderObject(BuildContext context) =>
      _RenderGrowingFittedBox(
        fit: fit,
        alignment: alignment,
        textDirection: Directionality.maybeOf(context),
        clipBehavior: clipBehavior,
      );
}

class _RenderGrowingFittedBox extends RenderFittedBox {
  _RenderGrowingFittedBox({
    super.fit,
    super.alignment,
    super.textDirection,
    super.clipBehavior,
  });

  double _scaledHeight(double width) {
    final box = child;
    if (box == null || !width.isFinite) return 0;
    final natural = box.getMaxIntrinsicWidth(double.infinity);
    if (natural <= 0) return 0;
    return box.getMaxIntrinsicHeight(natural) * width / natural;
  }

  @override
  double computeMinIntrinsicHeight(double width) => _scaledHeight(width);

  @override
  double computeMaxIntrinsicHeight(double width) => _scaledHeight(width);
}

/// A loading placeholder block: a [Skeleton] sweep laid out where the
/// loaded part goes; still under reduced motion.
class FitBone extends StatelessWidget {
  const FitBone({required this.height, this.width, this.radius = 8, super.key});

  final double height;
  final double? width;
  final double radius;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Skeleton.block(
      width: width ?? double.infinity,
      height: height,
      radius: radius,
    ),
  );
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
            alignment: AlignmentDirectional.centerStart,
            child: Button(label: ctaLabel, onPressed: onCta),
          ),
        ],
      ),
    );
  }
}
