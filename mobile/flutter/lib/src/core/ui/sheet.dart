import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/theme/tokens/fixed_colors.dart';
import 'package:apparule/src/core/theme/tokens/language_tokens.dart';
import 'package:apparule/src/core/theme/tokens/layout_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/adaptive/modal_host.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/app_platform.dart';
import 'package:apparule/src/core/ui/sheet_route.dart';
import 'package:material_ui/material_ui.dart';

/// The MI-10 stepper header spec (Figma 50:256): a full-bleed 4px progress
/// track and a centred "Step n of N · Label" caption.
@immutable
class SheetStepper {
  // No constructor asserts: list-length checks are not const-evaluable,
  // and sheets are const-constructed at call sites. Contract: [steps] is
  // non-empty and [current] indexes into it.
  const SheetStepper({required this.steps, required this.current});

  /// Ordered step labels (Measurements → Notes/Budget → Review).
  final List<String> steps;

  /// 0-based current step; the track fills `(current+1)/length`.
  final int current;
}

/// The Figma `overlay/modal-dim` scrim: black at 36%, behind every sheet and
/// modal layer.
const Color kModalDim = AppFixedColors.modalDim;

/// The Figma `size` axis: `default` (480px secondary-flow panel) / `wide`
/// (the 896px two-column post-detail panel). On phone widths both fill the
/// screen; the constraint matters on tablets.
enum SheetSize {
  /// The `default` variant (Dart keyword — value renamed).
  defaultSize(480),

  /// The `wide` variant.
  wide(896);

  const SheetSize(this.maxWidth);

  /// Panel width cap.
  final double maxWidth;
}

/// Sheet — the Figma `Sheet` set (50:296); web sibling `Sheet.tsx`. Axes:
/// `platform` mobile/desktop · `stepper` false/true · `size` default/wide.
/// The `platform` axis resolves to `mobile` by construction on Flutter
/// (the desktop variant is the web sibling's centred modal); C5 consumes
/// the `stepper: true` chrome. All secondary flows live in sheets
/// (design.md §3).
class Sheet extends StatelessWidget {
  const Sheet({
    required this.title,
    required this.child,
    this.stepper,
    this.size = SheetSize.defaultSize,
    this.onClose,
    this.platform,
    this.glass = false,
    this.cardWidth,
    this.compactHead = false,
    this.bodyPadding = const EdgeInsets.all(AppLayoutTokens.pageMargin),
    super.key,
  });

  /// Centred 16px semibold header title.
  final String title;

  /// The `stepper` axis — non-null renders the MI-10 stepper header.
  final SheetStepper? stepper;

  final SheetSize size;

  /// Override the handle drawing: iOS a 36 x 4 grabber, Android a 32 x 4
  /// drag handle with more room above (Figma `Sheet` Platform axis).
  final AppPlatform? platform;

  /// The card draws as frosted glass (the iPad Share Sheet Card): the
  /// surface at 94% over a 24 blur with a hairline edge. Phones ignore it.
  final bool glass;

  /// The iPad card's own width, where it is not the Sheet's 540 and 580.
  final double? cardWidth;

  /// The iPad card with its title on a 38 high head at the very top and a
  /// 4 high tail: Look Sheet, Repost and Comments.
  final bool compactHead;

  /// The padding around [child] inside the scrolling body.
  final EdgeInsetsGeometry bodyPadding;

  /// Close handler — defaults to popping the enclosing route.
  final VoidCallback? onClose;

  /// Sheet body (scrolls inside the 85%-height cap).
  final Widget child;

  /// Presents [Sheet] as the modal bottom layer (z `sheet`, design.md §2) on
  /// the root navigator, so the sheet and its [kModalDim] scrim cover the
  /// whole screen, tab bar included, down to the bottom edge.
  static Future<T?> show<T>(
    BuildContext context, {
    required String title,
    required Widget child,
    SheetStepper? stepper,
    SheetSize size = SheetSize.defaultSize,
    bool glass = false,
    double? cardWidth,
    bool compactHead = false,
    EdgeInsetsGeometry bodyPadding = const EdgeInsets.all(
      AppLayoutTokens.pageMargin,
    ),
  }) => showBuilt<T>(
    context,
    (context) => Sheet(
      title: title,
      stepper: stepper,
      size: size,
      glass: glass,
      cardWidth: cardWidth,
      compactHead: compactHead,
      bodyPadding: bodyPadding,
      child: child,
    ),
  );

  /// Presents the [Sheet] that [builder] draws: the modal bottom layer on
  /// compact windows, the window-centred card from medium windows up (so it
  /// centres on the whole window and its scrim dims the rail too). For a
  /// sheet whose title or body reads providers itself.
  ///
  /// The one way the app opens a modal sheet (the sheet guard test fails on
  /// any other): a tap on the scrim, Back, the close button and a swipe down
  /// all close it, and none of them drops typed text without asking
  /// ([SheetDraftGuard]).
  static Future<T?> showBuilt<T>(BuildContext context, WidgetBuilder builder) {
    if (!context.windowClass.isCompact) return showCard<T>(context, builder);
    final navigator = Navigator.of(context, rootNavigator: true);
    final localizations = MaterialLocalizations.of(context);
    late final SheetRoute<T> route;
    route = SheetRoute<T>(
      capturedThemes: InheritedTheme.capture(
        from: context,
        to: navigator.context,
      ),
      barrierLabel: localizations.scrimLabel,
      barrierOnTapHint: localizations.scrimOnTapHint(
        localizations.bottomSheetLabel,
      ),
      modalBarrierColor: kModalDim,
      builder: (context) =>
          route.watchDrafts(_OutsideCloses(child: builder(context))),
    );
    return navigator.push(route);
  }

  /// Opens [builder] centred on the window-wide host of a medium or expanded
  /// window, over [barrierColor] (clear for a menu), fading in; a tap on the
  /// scrim closes it.
  static Future<T?> showCard<T>(
    BuildContext context,
    WidgetBuilder builder, {
    Color barrierColor = kModalDim,
    Duration transitionDuration = const Duration(milliseconds: 200),
  }) {
    late final SheetCardRoute<T> route;
    route = SheetCardRoute<T>(
      barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
      barrierColor: barrierColor,
      transitionDuration: transitionDuration,
      transitionBuilder: (context, animation, secondaryAnimation, child) =>
          FadeTransition(opacity: animation, child: child),
      pageBuilder: (context, animation, secondaryAnimation) =>
          route.watchDrafts(
            Material(type: MaterialType.transparency, child: builder(context)),
          ),
    );
    return Navigator.of(
      ModalHost.contextFor(context),
      rootNavigator: true,
    ).push(route);
  }

  /// The width of a picker popover on an iPad window: the designed
  /// picker's own width (a month grid of seven 40 px days, three time chips
  /// of 100, a currency row), never stretched across a card.
  static const double popoverWidth = 360;

  /// Opens a picker ([child] under [title]) for the field [anchor] (its
  /// context): on an iPad window a popover of [width] beside the field, as
  /// iPadOS shows pickers (below the field, or above it when the room below
  /// is short; the page stays undimmed and a tap outside closes it), never a
  /// card centred over a dimmed window (C84); on a phone the bottom sheet of
  /// [show]. With [beside] it opens at the anchor's trailing side, level
  /// with it: the side rail's controls, which a card below would cover.
  static Future<T?> showAnchored<T>(
    BuildContext context, {
    required BuildContext anchor,
    required String title,
    required Widget child,
    double width = popoverWidth,
    bool beside = false,
  }) {
    if (context.windowClass.isCompact) {
      return show<T>(context, title: title, child: child);
    }
    final host = ModalHost.contextFor(context);
    final navigator = Navigator.of(host, rootNavigator: true);
    final field = anchor.findRenderObject();
    final ground = navigator.context.findRenderObject();
    var rect = Rect.zero;
    if (field is RenderBox && ground is RenderBox && field.hasSize) {
      rect = Rect.fromPoints(
        ground.globalToLocal(field.localToGlobal(Offset.zero)),
        ground.globalToLocal(
          field.localToGlobal(field.size.bottomRight(Offset.zero)),
        ),
      );
    }
    late final SheetCardRoute<T> route;
    route = SheetCardRoute<T>(
      barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
      barrierColor: Colors.transparent,
      transitionBuilder: (context, animation, secondaryAnimation, child) =>
          FadeTransition(opacity: animation, child: child),
      pageBuilder: (context, animation, secondaryAnimation) =>
          route.watchDrafts(
            Material(
              type: MaterialType.transparency,
              child: CustomSingleChildLayout(
                delegate: _PopoverLayout(
                  anchor: rect,
                  width: width,
                  padding: MediaQuery.paddingOf(context),
                  keyboard: MediaQuery.viewInsetsOf(context).bottom,
                  beside: beside,
                  textDirection: Directionality.of(anchor),
                ),
                child: _Popover(title: title, child: child),
              ),
            ),
          ),
    );
    return navigator.push(route);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final radii = theme.extension<AppRadii>()!;
    final typography = theme.extension<AppTypography>()!;

    final media = MediaQuery.of(context);
    final maxHeight = media.size.height * 0.85;
    final ios = AppPlatform.resolve(context, platform).isIos;
    // From medium windows up the sheet is a centred card with every corner
    // round, the page dimmed behind it (the iPad frames).
    final card = context.windowClass.hasRail;
    if (card) return _SheetCard(sheet: this);
    final cardWidth = size.maxWidth;

    // The surface runs to the screen's bottom edge; the home indicator or
    // gesture bar inset is padding inside it (Figma `Safe Area`).
    // Only the panel's own height: the scrim above it stays uncovered, so a
    // tap there closes the sheet.
    return Align(
      alignment: Alignment.bottomCenter,
      heightFactor: 1,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: cardWidth, maxHeight: maxHeight),
        child: ClipRRect(
          borderRadius: BorderRadius.vertical(top: Radius.circular(radii.xl)),
          child: ColoredBox(
            color: colors.bgElev,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                // Figma Sheet handle row: iOS 28 high with a 36 x 5 grabber,
                // Android a 32 x 4 drag handle with more room above.
                Padding(
                  padding: EdgeInsets.only(
                    top: ios ? AppSpaceTokens.s12 : AppSpaceTokens.s16,
                  ),
                  child: Container(
                    width: ios ? 36 : 32,
                    height: ios ? 5 : 4,
                    decoration: BoxDecoration(
                      color: colors.border,
                      borderRadius: BorderRadius.circular(radii.full),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpaceTokens.s12,
                    vertical: AppSpaceTokens.s8,
                  ),
                  child: Row(
                    children: <Widget>[
                      // Leading spacer balances the close button so the
                      // title centres optically (web sibling geometry).
                      const SizedBox(
                        width: AppLayoutTokens.touchTarget,
                        height: AppLayoutTokens.touchTarget,
                      ),
                      Expanded(
                        child: Text(
                          title,
                          textAlign: TextAlign.center,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: typography.body16SemiBold.copyWith(
                            color: colors.text,
                          ),
                        ),
                      ),
                      Semantics(
                        label: context.l10n.chatPhotoViewerClose,
                        button: true,
                        child: InkResponse(
                          onTap:
                              onClose ?? () => Navigator.of(context).maybePop(),
                          radius: 24,
                          child: SizedBox(
                            width: AppLayoutTokens.touchTarget,
                            height: AppLayoutTokens.touchTarget,
                            child: Icon(
                              AppIcons.close,
                              size: AppIconTokens.md,
                              color: colors.text,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                if (stepper != null) _StepperHeader(stepper: stepper!),
                Flexible(
                  child: SingleChildScrollView(
                    padding: bodyPadding,
                    child: child,
                  ),
                ),
                SizedBox(height: media.padding.bottom),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The width of an iPad sheet card: 540 in the mini's portrait and landscape
/// windows (shortest side 744), growing to 580 at the 11 inch's 834.
double sheetCardWidth(Size window) {
  final shortest = math.min(window.width, window.height);
  final grow = ((shortest - 744).clamp(0.0, 90.0)) * 40 / 90;
  return math.min(540 + grow, window.width - 2 * AppSpaceTokens.s16);
}

class _StepperHeader extends StatelessWidget {
  const _StepperHeader({required this.stepper});

  final SheetStepper stepper;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final motion = theme.extension<AppMotion>()!;
    final typography = theme.extension<AppTypography>()!;

    final fraction = (stepper.current + 1) / stepper.steps.length;

    return Column(
      children: <Widget>[
        SizedBox(
          height: 4,
          width: double.infinity,
          child: ColoredBox(
            color: colors.border,
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              // MI-10: the fill animates to the new fraction (300ms ease).
              child: AnimatedFractionallySizedBox(
                duration: motion.slow,
                curve: motion.standardEasing,
                widthFactor: fraction,
                heightFactor: 1,
                child: DecoratedBox(
                  decoration: BoxDecoration(gradient: colors.accentGradient),
                ),
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.only(top: AppSpaceTokens.s8),
          child: Text(
            context.l10n.uiASheetStep(
              stepper.current + 1,
              stepper.steps.length,
              stepper.steps[stepper.current],
            ),
            textAlign: TextAlign.center,
            style: typography.caption13.copyWith(color: colors.text2),
          ),
        ),
      ],
    );
  }
}

/// The iPad card (Figma Comments and Share Sheet cards): centred on the
/// window, every corner 20, no handle and no close button (the scrim and a
/// drag down on the head dismiss), the title on a 38 high head.
class _SheetCard extends StatefulWidget {
  const _SheetCard({required this.sheet});

  final Sheet sheet;

  @override
  State<_SheetCard> createState() => _SheetCardState();
}

class _SheetCardState extends State<_SheetCard> {
  double _drag = 0;

  void _update(DragUpdateDetails details) =>
      setState(() => _drag = math.max(0, _drag + details.delta.dy));

  void _end(DragEndDetails details) {
    if (_drag > 120 || (details.primaryVelocity ?? 0) > 700) {
      final close = widget.sheet.onClose;
      if (close != null) {
        close();
      } else {
        setState(() => _drag = 0);
        unawaited(Navigator.of(context).maybePop());
      }
    } else {
      setState(() => _drag = 0);
    }
  }

  @override
  Widget build(BuildContext context) {
    final sheet = widget.sheet;
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final radii = theme.extension<AppRadii>()!;
    final typography = theme.extension<AppTypography>()!;
    final media = MediaQuery.of(context);
    final radius = BorderRadius.circular(radii.xl);
    final body = Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onVerticalDragUpdate: _update,
          onVerticalDragEnd: _end,
          child: Padding(
            padding: EdgeInsets.only(
              top: sheet.compactHead ? 0 : AppSpaceTokens.s12,
            ),
            child: SizedBox(
              height: 52,
              width: double.infinity,
              child: Stack(
                alignment: Alignment.center,
                children: <Widget>[
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppLayoutTokens.touchTarget,
                    ),
                    child: Text(
                      sheet.title,
                      textAlign: TextAlign.center,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: typography.heading.copyWith(
                        color: colors.textPrimary,
                      ),
                    ),
                  ),
                  PositionedDirectional(
                    end: AppSpaceTokens.s8,
                    child: Semantics(
                      label: context.l10n.chatPhotoViewerClose,
                      button: true,
                      child: InkResponse(
                        onTap:
                            sheet.onClose ??
                            () => Navigator.of(context).maybePop(),
                        radius: 24,
                        child: SizedBox(
                          width: AppLayoutTokens.touchTarget,
                          height: AppLayoutTokens.touchTarget,
                          child: Icon(
                            AppIcons.close,
                            size: AppIconTokens.md,
                            color: colors.textPrimary,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        if (sheet.stepper != null) _StepperHeader(stepper: sheet.stepper!),
        Flexible(
          child: SingleChildScrollView(
            padding: sheet.bodyPadding,
            child: sheet.child,
          ),
        ),
        SizedBox(
          height: sheet.compactHead ? AppSpaceTokens.s4 : AppSpaceTokens.s12,
        ),
      ],
    );
    return Padding(
      padding: EdgeInsets.only(bottom: media.viewInsets.bottom),
      child: Center(
        child: Transform.translate(
          offset: Offset(0, _drag),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: sheet.cardWidth ?? sheetCardWidth(media.size),
              maxHeight: media.size.height * 0.85,
            ),
            child: ClipRRect(
              borderRadius: radius,
              child: sheet.glass
                  ? BackdropFilter(
                      filter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: colors.bgSurface.withValues(alpha: 0.94),
                          borderRadius: radius,
                          border: Border.all(color: colors.lineHairline),
                        ),
                        child: body,
                      ),
                    )
                  : ColoredBox(color: colors.bgSurface, child: body),
            ),
          ),
        ),
      ),
    );
  }
}

/// Places a picker popover beside its field: at the field's start edge,
/// below it with an 8 px gap, or above it when the room below is short;
/// kept 16 px inside the window's safe area and above the keyboard.
class _PopoverLayout extends SingleChildLayoutDelegate {
  const _PopoverLayout({
    required this.anchor,
    required this.width,
    required this.padding,
    required this.keyboard,
    this.beside = false,
    this.textDirection = TextDirection.ltr,
  });

  final Rect anchor;
  final double width;
  final EdgeInsets padding;
  final double keyboard;

  /// At the anchor's trailing side, its top level with the anchor's.
  final bool beside;
  final TextDirection textDirection;

  static const double _gap = AppSpaceTokens.s8;
  static const double _edge = AppSpaceTokens.s16;

  double _bottomLimit(Size size) =>
      size.height - math.max(padding.bottom, keyboard) - _edge;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) {
    final size = constraints.biggest;
    if (beside) {
      final across = math.min(width, size.width - 2 * _edge);
      final room = _bottomLimit(size) - padding.top - _edge;
      return BoxConstraints(
        minWidth: across,
        maxWidth: across,
        maxHeight: room.clamp(0.0, size.height),
      );
    }
    final below = _bottomLimit(size) - anchor.bottom - _gap;
    final above = anchor.top - _gap - padding.top - _edge;
    final room = math.max(below, above);
    return BoxConstraints(
      minWidth: math.min(width, size.width - 2 * _edge),
      maxWidth: math.min(width, size.width - 2 * _edge),
      maxHeight: math.max(room, size.height * 0.4).clamp(0.0, size.height),
    );
  }

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    if (beside) {
      final top = padding.top + _edge;
      final bottom = _bottomLimit(size);
      final x = textDirection == TextDirection.rtl
          ? anchor.left - _gap - childSize.width
          : anchor.right + _gap;
      final y = anchor.top.clamp(
        top,
        math.max(top, bottom - childSize.height),
      );
      return Offset(
        x.clamp(_edge, math.max(_edge, size.width - _edge - childSize.width)),
        y.toDouble(),
      );
    }
    final left = anchor.left.clamp(
      _edge + padding.left,
      math.max(_edge, size.width - padding.right - _edge - childSize.width),
    );
    final bottom = _bottomLimit(size);
    final top = padding.top + _edge;
    final under = anchor.bottom + _gap;
    final over = anchor.top - _gap - childSize.height;
    final double y;
    if (under + childSize.height <= bottom) {
      y = under;
    } else if (over >= top) {
      y = over;
    } else {
      y = (bottom - childSize.height)
          .clamp(top, math.max(top, bottom))
          .toDouble();
    }
    return Offset(left.toDouble(), y);
  }

  @override
  bool shouldRelayout(_PopoverLayout oldDelegate) =>
      anchor != oldDelegate.anchor ||
      width != oldDelegate.width ||
      padding != oldDelegate.padding ||
      keyboard != oldDelegate.keyboard ||
      beside != oldDelegate.beside ||
      textDirection != oldDelegate.textDirection;
}

/// The popover card of [Sheet.showAnchored]: the Surface with a hairline
/// edge and every corner 20, the title on a 38 high head, the picker under
/// it scrolling when the room is short.
class _Popover extends StatelessWidget {
  const _Popover({required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final radii = theme.extension<AppRadii>()!;
    final typography = theme.extension<AppTypography>()!;
    final radius = BorderRadius.circular(radii.xl);
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: radius,
        boxShadow: const <BoxShadow>[
          BoxShadow(
            color: AppFixedColors.shadowSheet,
            blurRadius: 24,
            offset: Offset(0, 8),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: radius,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: colors.bgSurface,
            borderRadius: radius,
            border: Border.all(color: colors.lineHairline),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.only(top: AppSpaceTokens.s12),
                child: SizedBox(
                  height: 52,
                  child: Center(
                    child: Text(
                      title,
                      textAlign: TextAlign.center,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: typography.heading.copyWith(
                        color: colors.textPrimary,
                      ),
                    ),
                  ),
                ),
              ),
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(AppLayoutTokens.pageMargin),
                  child: child,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Closes the sheet on a tap anywhere outside the body [child] draws, for a
/// body that spreads over the whole route (the bottom sheet's surface would
/// otherwise swallow the tap before the scrim sees it).
class _OutsideCloses extends StatelessWidget {
  const _OutsideCloses({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Stack(
    // The body keeps the sheet's own constraints (its full width).
    fit: StackFit.passthrough,
    children: <Widget>[
      Positioned.fill(
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          excludeFromSemantics: true,
          onTap: () => unawaited(Navigator.of(context).maybePop()),
        ),
      ),
      child,
    ],
  );
}
