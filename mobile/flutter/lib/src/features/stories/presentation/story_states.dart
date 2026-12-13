import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/app_theme.dart';
import 'package:apparule/src/core/theme/tokens/layout_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/app_platform.dart';
import 'package:apparule/src/core/ui/header.dart';
import 'package:apparule/src/core/ui/skeleton.dart';
import 'package:apparule/src/core/ui/state_message.dart';
import 'package:apparule/src/core/ui/story_progress_bar.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// The card a story plays in on a medium or expanded window: a 9:16 card
/// centred on the dark ground with the reply bar under it (the iPad Story
/// frames). Phones play full screen and have none.
class StoryCard {
  const StoryCard._(this.window, this.width, this.height);

  /// The 12 gap and 44 reply bar under the card.
  static const double replyBlock = 56;
  static const double _chrome = 123;
  static const double minHeight = 320;
  static const double neighbourScale = 0.84;
  static const double radius = 20;

  final Size window;
  final double width;
  final double height;

  /// The card for the window, or null on a compact one.
  static StoryCard? of(BuildContext context) {
    final window = context.windowSize;
    if (WindowClass.of(window).isCompact) return null;
    var h = (window.height - _chrome).clamp(minHeight, double.infinity);
    var w = h * 9 / 16;
    final maxW = window.width - 48;
    if (w > maxW) {
      w = maxW;
      h = w * 16 / 9;
    }
    return StoryCard._(window, w, h);
  }

  double get blockHeight => height + replyBlock;
  double get blockTop => window.height > window.width ? 30 : 24;

  /// Beside the card the next and previous people peek in, smaller.
  double get neighbourWidth => width * neighbourScale;
  double get gap => WindowClass.of(window).isExpanded ? 24 : 67;

  /// How much wider than the window the row of cards is laid out, so the
  /// people past either edge are drawn when the row moves (see
  /// [stripShift]).
  static const double stripWidthFactor = 2;

  /// The distance between two neighbouring cards' centres.
  double get pitch => gap + (width + neighbourWidth) / 2;

  /// How far the row of [count] cards moves sideways at [page] so that its
  /// ends stop at the window's margins; a row narrower than the window is
  /// centred in it.
  static double stripShift(StoryCard card, double page, int count) {
    if (count < 1) return 0;
    final w = card.window.width;
    final margin = AdaptiveMetrics.pageMargin(w);
    double half(int i) {
      final away = (page - i).abs().clamp(0.0, 1.0);
      return card.width * (1 - (1 - neighbourScale) * away) / 2;
    }

    final left = w / 2 - page * card.pitch - half(0);
    final right = w / 2 + (count - 1 - page) * card.pitch + half(count - 1);
    // A row narrower than the window sits centred in it.
    if (right - left <= w - 2 * margin) return w / 2 - (left + right) / 2;
    if (left > margin) return margin - left;
    if (right < w - margin) return w - margin - right;
    return 0;
  }
}

/// The [StoryCard] a story lays itself out in, read by [StoryMetrics].
class StoryCardScope extends InheritedWidget {
  const StoryCardScope({required this.card, required super.child, super.key});

  final StoryCard card;

  static StoryCard? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<StoryCardScope>()?.card;

  @override
  bool updateShouldNotify(StoryCardScope old) => card.window != old.card.window;
}

/// The card's slate, rounded body with [child] (a story, a loading or an
/// error view) laid out in it by [StoryMetrics].
class StoryCardFrame extends StatelessWidget {
  const StoryCardFrame({required this.card, required this.child, super.key});

  final StoryCard card;
  final Widget child;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: card.width,
    height: card.blockHeight,
    child: StoryCardScope(
      card: card,
      child: Stack(
        children: <Widget>[
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            height: card.height,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: context.appColors.overlayScrim,
                borderRadius: BorderRadius.circular(StoryCard.radius),
              ),
            ),
          ),
          Positioned.fill(child: child),
        ],
      ),
    ),
  );
}

/// Where the Figma story frames put things, per platform: the progress bar
/// sits 2 dp (iOS) or 8 dp (Android) under the status bar and the media
/// box is a 9:16 picture under it. On a medium or expanded window the story
/// lays out in its [StoryCard] instead.
class StoryMetrics {
  StoryMetrics(BuildContext context, {double? height})
    : ios = AppPlatform.resolve(context).isIos,
      card = StoryCardScope.maybeOf(context),
      size = StoryCardScope.maybeOf(context) == null
          ? MediaQuery.sizeOf(context)
          : Size(
              StoryCardScope.maybeOf(context)!.width,
              StoryCardScope.maybeOf(context)!.blockHeight,
            ),
      top = StoryCardScope.maybeOf(context) == null
          ? MediaQuery.paddingOf(context).top
          : 0,
      safeBottom = StoryCardScope.maybeOf(context) == null
          ? MediaQuery.paddingOf(context).bottom
          : 0 {
    final ratio = ios ? 693 / 393 : 732 / 412;
    mediaHeight = card != null
        ? card!.height
        : (size.width * ratio).clamp(0, size.height - top - 110);
    if (height != null) mediaHeight = height;
  }

  final bool ios;
  final StoryCard? card;
  final Size size;
  final double top;
  final double safeBottom;
  late double mediaHeight;

  double get progressTop => top + (card != null ? 12 : (ios ? 8 : 12));
  double get headerTop => progressTop + 20;
  double get mediaBottom => top + mediaHeight;
  double get replyBottom => card != null
      ? 0
      : (ios ? 32.0 : 40.0) > safeBottom - 2
      ? (ios ? 32.0 : 40.0)
      : safeBottom - 2;

  /// The reply bar spans the card; on a phone it sits a bar margin in.
  double get replyInset => card != null ? 0 : AppLayoutTokens.barMargin;

  /// The media's corners: the card's, none full screen.
  BorderRadius get mediaRadius => card != null
      ? BorderRadius.circular(StoryCard.radius)
      : BorderRadius.zero;

  /// The top of the `StateMessage` box, padding included (Figma instance y
  /// 276 iOS, 307.5 Android).
  double get stateTop =>
      card != null ? card!.height / 2 - 120 : (ios ? 276.0 : 307.5);
}

/// The dark ground every story frame sits on, in Light and Dark.
class StoryGround extends StatelessWidget {
  const StoryGround({required this.child, this.dark = false, super.key});

  final Widget child;

  /// Draws the window in the dark theme as the phone does, for a camera
  /// that fills a medium or expanded window edge to edge.
  final bool dark;

  @override
  Widget build(BuildContext context) {
    // A medium or expanded window keeps the app's own mode: the ground and
    // the card follow Light and Dark as the iPad frames do.
    if (!dark && !WindowClass.of(context.windowSize).isCompact) {
      return AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle.light,
        child: ColoredBox(color: context.appColors.bgImmersive, child: child),
      );
    }
    return Theme(
      data: AppTheme.dark(),
      child: Builder(
        builder: (context) => AnnotatedRegion<SystemUiOverlayStyle>(
          value: SystemUiOverlayStyle.light,
          child: ColoredBox(color: context.appColors.bgImmersive, child: child),
        ),
      ),
    );
  }
}

/// Story Viewer · Loading: skeleton media, the empty progress bar and the
/// avatar and name lines.
class StoryLoadingView extends StatelessWidget {
  const StoryLoadingView({super.key});

  @override
  Widget build(BuildContext context) {
    final m = StoryMetrics(context);
    return Stack(
      children: <Widget>[
        Positioned(
          left: 0,
          right: 0,
          top: m.top,
          height: m.mediaHeight,
          child: ClipRRect(
            borderRadius: m.mediaRadius,
            child: const Skeleton(
              kind: SkeletonKind.media,
              tone: SkeletonTone.onMedia,
            ),
          ),
        ),
        Positioned(
          left: AppLayoutTokens.pageMargin,
          right: AppLayoutTokens.pageMargin,
          top: m.progressTop,
          child: const StoryProgressBar(count: 5, current: 2),
        ),
        PositionedDirectional(
          start: AppLayoutTokens.topBarInset + 2,
          top: m.headerTop + 6,
          child: const Skeleton.block(width: 44, height: 44, round: true),
        ),
        PositionedDirectional(
          start: 62,
          top: m.headerTop + 14,
          child: const Skeleton.block(width: 120, height: 12),
        ),
        PositionedDirectional(
          start: 62,
          top: m.headerTop + 32,
          child: const Skeleton.block(width: 80, height: 12),
        ),
      ],
    );
  }
}

/// The iPad State Card: a 409 wide surface card, every corner 20, 24 around
/// the message, centred on the story card's slate; a message taller than the
/// card (large text) scrolls inside it.
class StoryStateCard extends StatelessWidget {
  const StoryStateCard({
    required this.child,
    this.maxWidth = double.infinity,
    super.key,
  });

  static const double width = 409;

  final Widget child;

  /// The widest the card may be: a window's viewfinder card narrower than
  /// [width] takes the card 16 in from each side.
  final double maxWidth;

  @override
  Widget build(BuildContext context) => Container(
    width: maxWidth < width ? maxWidth : width,
    padding: const EdgeInsets.all(AppSpaceTokens.s24),
    decoration: BoxDecoration(
      color: context.appColors.bgSurface,
      borderRadius: BorderRadius.circular(StoryCard.radius),
    ),
    child: SingleChildScrollView(
      child: Center(widthFactor: 1, heightFactor: 1, child: child),
    ),
  );
}

/// Story Viewer · Error and No Access: the empty progress bar, a close and
/// the centred message.
class StoryProblemView extends StatelessWidget {
  const StoryProblemView({
    required this.title,
    required this.body,
    required this.actionLabel,
    required this.onAction,
    required this.onClose,
    this.gone = false,
    super.key,
  });

  final String title;
  final String body;
  final String actionLabel;
  final VoidCallback onAction;
  final VoidCallback? onClose;

  /// No Access (a lock on an accent tint) rather than Error.
  final bool gone;

  @override
  Widget build(BuildContext context) {
    final m = StoryMetrics(context);
    final message = StateMessage(
      kind: gone ? StateMessageKind.empty : StateMessageKind.error,
      icon: gone ? AppIcons.lock : AppIcons.alertCircle,
      title: title,
      body: body,
      actionLabel: actionLabel,
      onAction: onAction,
    );
    return Stack(
      children: <Widget>[
        if (!gone)
          Positioned(
            left: 16,
            right: 16,
            top: m.progressTop,
            child: const StoryProgressBar(count: 5, current: 2),
          ),
        if (!gone && onClose != null)
          Positioned(
            left: 0,
            right: 0,
            top: m.headerTop,
            child: AppHeader(
              style: AppHeaderStyle.onMedia,
              trailing: AppCloseButton(
                onPressed: onClose,
                semanticLabel: context.l10n.storyCloseLabel,
              ),
            ),
          ),
        if (m.card != null)
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            height: m.card!.height,
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(
                  vertical: AppSpaceTokens.s16,
                ),
                child: StoryStateCard(
                  maxWidth: m.card!.width - 32,
                  child: message,
                ),
              ),
            ),
          )
        else
          Positioned(
            left: 0,
            right: 0,
            top: m.stateTop,
            child: Center(child: message),
          ),
      ],
    );
  }
}
