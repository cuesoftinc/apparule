import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/app_theme.dart';
import 'package:apparule/src/core/ui/app_platform.dart';
import 'package:apparule/src/core/ui/media_action.dart';
import 'package:apparule/src/core/ui/skeleton.dart';
import 'package:apparule/src/core/ui/state_message.dart';
import 'package:apparule/src/core/ui/story_progress_bar.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

/// Where the Figma story frames put things, per platform: the progress bar
/// sits 2 dp (iOS) or 8 dp (Android) under the status bar and the media
/// box is a 9:16 picture under it.
class StoryMetrics {
  StoryMetrics(BuildContext context, {double? height})
    : ios = AppPlatform.resolve(context).isIos,
      size = MediaQuery.sizeOf(context),
      top = MediaQuery.paddingOf(context).top,
      safeBottom = MediaQuery.paddingOf(context).bottom {
    final ratio = ios ? 693 / 393 : 732 / 412;
    mediaHeight = (size.width * ratio).clamp(0, size.height - top - 110);
    if (height != null) mediaHeight = height;
  }

  final bool ios;
  final Size size;
  final double top;
  final double safeBottom;
  late double mediaHeight;

  double get progressTop => top + (ios ? 2 : 8);
  double get headerTop => progressTop + 15;
  double get mediaBottom => top + mediaHeight;
  double get replyBottom => (ios ? 32.0 : 40.0) > safeBottom - 2
      ? (ios ? 32.0 : 40.0)
      : safeBottom - 2;

  /// The top of the state block (Figma y 276 iOS, 307.5 Android) less the
  /// 32 dp padding a `StateMessage` carries.
  double get stateTop => (ios ? 276.0 : 307.5) - 32;
}

/// The dark ground every story frame sits on, in Light and Dark.
class StoryGround extends StatelessWidget {
  const StoryGround({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context) => Theme(
    data: AppTheme.dark(),
    child: Builder(
      builder: (context) => AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle.light,
        child: ColoredBox(color: context.appColors.bgImmersive, child: child),
      ),
    ),
  );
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
          child: const Skeleton(
            kind: SkeletonKind.media,
            tone: SkeletonTone.onMedia,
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
            top: m.headerTop + 4,
            child: MediaAction(
              kind: MediaActionKind.close,
              layout: MediaActionLayout.rail,
              onPressed: onClose,
              semanticLabel: context.l10n.storyCloseLabel,
            ),
          ),
        Positioned(
          left: 0,
          right: 0,
          top: m.stateTop,
          child: Center(
            child: StateMessage(
              kind: gone ? StateMessageKind.empty : StateMessageKind.error,
              icon: gone ? LucideIcons.lock : LucideIcons.circleAlert,
              title: title,
              body: body,
              actionLabel: actionLabel,
              onAction: onAction,
            ),
          ),
        ),
      ],
    );
  }
}
