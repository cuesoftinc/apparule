import 'dart:math' as math;

import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:material_ui/material_ui.dart';

/// Where the actions sit: grouped with the copy (sign-in), or at the end of
/// the page, still while the pages swipe (a pager's dots and Next).
enum MediaPageActions { withCopy, atEnd }

/// A whole-screen page built around one picture or clip, for medium and
/// expanded windows (C84): never the phone screen lifted into a column.
///
/// Portrait: an optional [topRow], the media across the full width
/// ([portraitMediaShare] of the window height), then the copy at a
/// readable width with the actions beside it (grouped), or under it in a
/// footer row with the [progress] at its start (at the end). Landscape: the
/// media fills the left of the window from edge to edge and the copy and
/// the actions stand in the pane beside it ([AdaptiveMetrics.sidePaneWidth]).
///
/// A pager passes an [itemCount] above one and its [controller]: the media
/// and copy of each page swipe while the top row and the actions stay put
/// (actions [MediaPageActions.atEnd]). The copy scrolls when large text needs
/// more room than the window has.
class AdaptiveMediaPage extends StatelessWidget {
  const AdaptiveMediaPage({
    required this.mediaBuilder,
    required this.copyBuilder,
    required this.actions,
    this.progress,
    this.topRow,
    this.itemCount = 1,
    this.controller,
    this.onPageChanged,
    this.actionsPlacement = MediaPageActions.withCopy,
    this.centredStack = false,
    this.portraitMediaShare = 0.62,
    this.ground,
    super.key,
  }) : assert(
         itemCount == 1 || controller != null,
         'a pager needs its controller', // l10n-ok
       ),
       assert(
         itemCount == 1 || actionsPlacement == MediaPageActions.atEnd,
         'a pager keeps its actions still at the end', // l10n-ok
       );

  /// The media of page `index`, laid out to fill its box.
  final Widget Function(BuildContext context, int index) mediaBuilder;

  /// The copy of page `index`.
  final Widget Function(BuildContext context, int index) copyBuilder;

  /// The controls, the same on every page.
  final Widget actions;

  /// A pager's progress (the page dots): at the start of the footer row in
  /// portrait, above the actions in landscape.
  final Widget? progress;

  /// The row above the media in portrait and at the top of the pane in
  /// landscape (the mark and Skip).
  final Widget? topRow;

  final int itemCount;
  final PageController? controller;
  final ValueChanged<int>? onPageChanged;
  final MediaPageActions actionsPlacement;

  /// In portrait the copy and the actions stand in one centred column under
  /// the media, never side by side.
  final bool centredStack;

  /// The share of the window height the media takes in portrait.
  final double portraitMediaShare;

  /// The page ground; the Surface when null.
  final Color? ground;

  /// The top row's height.
  static const double topRowHeight = 56;

  /// The least room the page keeps above the window's bottom edge.
  static const double bottomRoom = 32;

  /// The narrowest copy that keeps grouped actions beside it in portrait.
  static const double minCopyWidth = 280;

  /// The height end-placed actions take in the landscape pane: the page
  /// dots, their gap and one button, so the copy above keeps clear of them.
  static const double endActionsHeight = 80;

  /// The portrait footer row of end-placed actions: one button high (the
  /// copy keeps this clear above it; a larger text size scrolls).
  static const double footerHeight = 48;

  /// The copy's box on the first page, for layout tests.
  @visibleForTesting
  static const Key copyKey = ValueKey<String>('media-page-copy');

  /// The media's box on the first page, for layout tests.
  @visibleForTesting
  static const Key mediaKey = ValueKey<String>('media-page-media');

  /// The actions' box, for layout tests.
  @visibleForTesting
  static const Key actionsKey = ValueKey<String>('media-page-actions');

  @override
  Widget build(BuildContext context) {
    final window = MediaQuery.sizeOf(context);
    return Scaffold(
      backgroundColor: ground ?? context.appColors.bgSurface,
      body: AdaptiveMetrics.isLandscape(window)
          ? _landscape(context, window)
          : _portrait(context, window),
    );
  }

  bool get _atEnd => actionsPlacement == MediaPageActions.atEnd;

  Widget _pages(Widget Function(BuildContext context, int index) page) {
    if (itemCount == 1) return Builder(builder: (context) => page(context, 0));
    return PageView.builder(
      controller: controller,
      itemCount: itemCount,
      onPageChanged: onPageChanged,
      itemBuilder: page,
    );
  }

  /// The media box shows the Raised fill until its picture decodes.
  Widget _media(BuildContext context, int index) => SizedBox.expand(
    key: index == 0 ? mediaKey : null,
    child: ColoredBox(
      color: context.appColors.bgRaised,
      child: ClipRect(child: mediaBuilder(context, index)),
    ),
  );

  Widget _actions() => KeyedSubtree(key: actionsKey, child: actions);

  /// Lays [child] out at its own height, so a caller's full-height column
  /// stands centred beside its neighbour instead of stretching.
  static Widget _hug(Widget child) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: <Widget>[child],
  );

  Widget _portrait(BuildContext context, Size window) {
    final padding = MediaQuery.paddingOf(context);
    final scale = MediaQuery.textScalerOf(context);
    final margin = AdaptiveMetrics.pageMargin(window.width);
    final content = window.width - 2 * margin;
    final actionsWidth = AdaptiveMetrics.actionsColumnWidth(content);
    // End-placed actions sit in a footer row under the copy; grouped ones
    // stand in a column beside it.
    // Grouped actions stand beside the copy while it keeps [minCopyWidth];
    // in a narrower window (a route leaving for a column) they go under it.
    final stacked =
        !_atEnd &&
        (centredStack ||
            content - actionsWidth - AdaptiveMetrics.columnGap < minCopyWidth);
    final copyWidth = _atEnd || stacked
        ? content.clamp(0.0, AdaptiveMetrics.readableWidth)
        : (content - actionsWidth - AdaptiveMetrics.columnGap).clamp(
            0.0,
            AdaptiveMetrics.readableWidth,
          );
    final mediaHeight = (window.height * portraitMediaShare).roundToDouble();
    final bottom = padding.bottom > bottomRoom ? padding.bottom : bottomRoom;
    final top = topRow;

    Widget page(BuildContext context, int index) {
      final copy = SizedBox(
        key: index == 0 ? copyKey : null,
        width: copyWidth,
        child: _hug(copyBuilder(context, index)),
      );
      // The lower part takes at least the room the media leaves and grows
      // with large text, measured by its own layout (never intrinsics).
      return LayoutBuilder(
        builder: (context, box) => CustomScrollView(
          slivers: <Widget>[
            SliverToBoxAdapter(
              child: SizedBox(
                height: mediaHeight,
                child: _media(context, index),
              ),
            ),
            SliverToBoxAdapter(
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  minHeight: (box.maxHeight - mediaHeight).clamp(
                    0.0,
                    double.infinity,
                  ),
                ),
                child: Padding(
                  padding: EdgeInsets.fromLTRB(
                    margin,
                    AppSpaceTokens.s32,
                    margin,
                    bottom +
                        (_atEnd
                            ? scale.scale(footerHeight) + AppSpaceTokens.s24
                            : 0),
                  ),
                  child: _atEnd
                      ? Align(
                          alignment: AlignmentDirectional.topStart,
                          child: copy,
                        )
                      : stacked
                      ? Column(
                          crossAxisAlignment: centredStack
                              ? CrossAxisAlignment.center
                              : CrossAxisAlignment.start,
                          spacing: AppSpaceTokens.s24,
                          children: <Widget>[
                            copy,
                            SizedBox(
                              width: centredStack
                                  ? math.min(copyWidth, 440)
                                  : copyWidth,
                              child: _actions(),
                            ),
                          ],
                        )
                      // The copy and the grouped actions stand centred, side
                      // by side, in the room under the media.
                      : Align(
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: <Widget>[
                              copy,
                              SizedBox(
                                width: actionsWidth,
                                child: _hug(_actions()),
                              ),
                            ],
                          ),
                        ),
                ),
              ),
            ),
          ],
        ),
      );
    }

    final dots = progress;
    return Padding(
      padding: EdgeInsets.only(top: padding.top),
      child: Column(
        children: <Widget>[
          if (top != null)
            SizedBox(
              height: topRowHeight,
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: margin),
                child: top,
              ),
            ),
          Expanded(
            child: Stack(
              children: <Widget>[
                Positioned.fill(child: _pages(page)),
                if (_atEnd)
                  Positioned(
                    left: margin,
                    right: margin,
                    bottom: bottom,
                    child: Row(
                      children: <Widget>[
                        ?dots,
                        const Spacer(),
                        SizedBox(width: actionsWidth, child: _actions()),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _landscape(BuildContext context, Size window) {
    final padding = MediaQuery.paddingOf(context);
    final scale = MediaQuery.textScalerOf(context);
    final pane = AdaptiveMetrics.sidePaneWidth(window.width);
    final margin = AdaptiveMetrics.pageMargin(window.width);
    final end = padding.right + margin;
    final bottom = padding.bottom > bottomRoom ? padding.bottom : bottomRoom;
    final top = topRow;

    Widget copyPane(BuildContext context, int index) => Padding(
      padding: EdgeInsetsDirectional.only(
        start: margin,
        end: end,
        top: padding.top + (top != null ? topRowHeight : AppSpaceTokens.s24),
        bottom: bottom + (_atEnd ? scale.scale(endActionsHeight) : 0),
      ),
      child: LayoutBuilder(
        builder: (context, box) => SingleChildScrollView(
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: box.maxHeight),
            child: Column(
              key: index == 0 ? copyKey : null,
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                copyBuilder(context, index),
                if (!_atEnd) ...<Widget>[
                  const SizedBox(height: AppSpaceTokens.s24),
                  _actions(),
                ],
              ],
            ),
          ),
        ),
      ),
    );

    Widget page(BuildContext context, int index) => Row(
      children: <Widget>[
        Expanded(child: _media(context, index)),
        SizedBox(width: pane, child: copyPane(context, index)),
      ],
    );

    return Stack(
      children: <Widget>[
        Positioned.fill(child: _pages(page)),
        if (top != null)
          PositionedDirectional(
            top: padding.top,
            end: 0,
            width: pane,
            height: topRowHeight,
            child: Padding(
              padding: EdgeInsetsDirectional.only(start: margin, end: end),
              child: top,
            ),
          ),
        if (_atEnd)
          PositionedDirectional(
            end: end,
            width: pane - margin - end,
            bottom: bottom,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: AppSpaceTokens.s16,
              children: <Widget>[
                if (progress != null) Center(child: progress),
                _actions(),
              ],
            ),
          ),
      ],
    );
  }
}
