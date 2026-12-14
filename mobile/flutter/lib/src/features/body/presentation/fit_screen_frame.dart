import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/core/ui/scroll_inset.dart';
import 'package:apparule/src/core/ui/skeleton.dart';
import 'package:flutter/rendering.dart' show RenderFittedBox;
import 'package:material_ui/material_ui.dart';

/// The page both fit screens (Your Body, Try On) draw on: the ground colour,
/// the header, the content, and the bottom action ([bottom]: the order row or
/// a button) at the end of the content, never pinned. Short content scrolls.
/// On a wide window the action stays [wideBarWidth] across, centred.
class FitScreenFrame extends StatelessWidget {
  const FitScreenFrame({
    required this.header,
    required this.children,
    this.bottom,
    super.key,
  });

  /// The width of the action on a medium or expanded window.
  static const double wideBarWidth = 480;

  final Widget header;
  final List<Widget> children;

  /// The action ending the content (a button or the order row).
  final Widget? bottom;

  @override
  Widget build(BuildContext context) {
    final bar = bottom;
    final body = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        header,
        Expanded(
          child: LayoutBuilder(
            builder: (context, viewport) => FitViewport(
              height: viewport.maxHeight,
              child: CustomScrollView(
                slivers: <Widget>[
                  SliverPadding(
                    padding: appScrollPadding(context, EdgeInsets.zero),
                    sliver: SliverFillRemaining(
                      hasScrollBody: false,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: <Widget>[
                          ...children,
                          if (bar != null)
                            AppEndAction(
                              maxWidth: context.windowClass.isCompact
                                  ? null
                                  : wideBarWidth,
                              child: bar,
                            ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
    return Scaffold(
      backgroundColor: context.pageGround,
      body: SafeArea(child: body),
    );
  }
}

/// FitViewport — the height of a [FitScreenFrame]'s scrolling content, under
/// its header, so a part sized to the first screen (Try On's picture, which
/// leaves room for its note) can read it.
class FitViewport extends InheritedWidget {
  const FitViewport({required this.height, required super.child, super.key});

  final double height;

  /// The height, or null outside a [FitScreenFrame].
  static double? maybeHeightOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<FitViewport>()?.height;

  @override
  bool updateShouldNotify(FitViewport oldWidget) => height != oldWidget.height;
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
