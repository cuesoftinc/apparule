import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/app_theme.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/core/ui/app_platform.dart';
import 'package:apparule/src/core/ui/media_action.dart';
import 'package:apparule/src/core/ui/skeleton.dart';
import 'package:apparule/src/core/ui/state_message.dart';
import 'package:apparule/src/core/ui/story_progress_bar.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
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

  /// The distance between two neighbouring cards' centres.
  double get pitch => gap + (width + neighbourWidth) / 2;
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
  const StoryCardFrame({
    required this.card,
    required this.child,
    this.scrim = true,
    super.key,
  });

  final StoryCard card;
  final Widget child;

  /// False for an error or no access card: the body shows no slate and its
  /// [StoryStateCard] may stand wider than the card.
  final bool scrim;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: card.width,
    height: card.blockHeight,
    child: StoryCardScope(
      card: card,
      child: Stack(
        clipBehavior: scrim ? Clip.hardEdge : Clip.none,
        children: <Widget>[
          if (scrim)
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

  double get progressTop => top + (card != null ? 12 : (ios ? 2 : 8));
  double get headerTop => progressTop + 15;
  double get mediaBottom => top + mediaHeight;
  double get replyBottom => card != null
      ? 0
      : (ios ? 32.0 : 40.0) > safeBottom - 2
      ? (ios ? 32.0 : 40.0)
      : safeBottom - 2;

  /// The reply bar spans the card; on a phone it sits 16 in.
  double get replyInset => card != null ? 0 : 16;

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
  const StoryGround({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    // A medium or expanded window keeps the app's own mode: the ground and
    // the card follow Light and Dark as the iPad frames do.
    if (!WindowClass.of(context.windowSize).isCompact) {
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
          left: 16,
          right: 16,
          top: m.progressTop,
          child: const StoryProgressBar(count: 5, current: 2),
        ),
        Positioned(
          left: 16,
          top: m.headerTop + 2,
          child: const Skeleton.block(width: 44, height: 44, round: true),
        ),
        Positioned(
          left: 68,
          top: m.headerTop + 8,
          child: const Skeleton.block(width: 120, height: 12),
        ),
        Positioned(
          left: 68,
          top: m.headerTop + 26,
          child: const Skeleton.block(width: 80, height: 12),
        ),
      ],
    );
  }
}

/// The iPad State Card: a 409 wide surface card, every corner 20, 24 around
/// the message, centred on the whole window over the dark ground.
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
    padding: const EdgeInsets.all(24),
    decoration: BoxDecoration(
      color: context.appColors.bgSurface,
      borderRadius: BorderRadius.circular(StoryCard.radius),
    ),
    child: Center(widthFactor: 1, heightFactor: 1, child: child),
  );
}

/// [child] centred on the window's centre from inside a [StoryCard] frame,
/// which sits [StoryCard.blockTop] down the window.
class StoryWindowCentre extends StatelessWidget {
  const StoryWindowCentre({required this.card, required this.child, super.key});

  final StoryCard card;
  final Widget child;

  @override
  Widget build(BuildContext context) => Positioned(
    left: (card.width - StoryStateCard.width) / 2,
    width: StoryStateCard.width,
    top: card.window.height / 2 - card.blockTop,
    child: FractionalTranslation(
      translation: const Offset(0, -0.5),
      child: child,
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
      icon: gone ? LucideIcons.lock : LucideIcons.circleAlert,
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
            right: 8,
            top: m.card != null ? 18 : m.headerTop + 4,
            child: MediaAction(
              kind: MediaActionKind.close,
              layout: MediaActionLayout.rail,
              onPressed: onClose,
              semanticLabel: context.l10n.storyCloseLabel,
            ),
          ),
        if (m.card != null)
          StoryWindowCentre(
            card: m.card!,
            child: StoryStateCard(child: message),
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
