import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/layout_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/app_screen.dart';
import 'package:apparule/src/core/ui/chip.dart';
import 'package:apparule/src/core/ui/rsvp_control.dart' as ui;
import 'package:apparule/src/core/ui/skeleton.dart';
import 'package:apparule/src/core/ui/skeleton_row.dart';
import 'package:apparule/src/core/ui/state_message.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/core/utils/seed_media.dart';
import 'package:apparule/src/features/live_events/domain/live_event.dart';
import 'package:apparule/src/features/live_events/presentation/live_layout.dart';
import 'package:apparule/src/routing/leave_screen.dart';
import 'package:material_ui/material_ui.dart';

/// A state that replaces a live or event screen's body: the icon disc, a
/// title, one line and one action, centred above the home indicator.
class LiveStateView extends StatelessWidget {
  const LiveStateView.empty({
    required this.icon,
    required this.title,
    this.body,
    this.actionLabel,
    this.onAction,
    super.key,
  }) : kind = StateMessageKind.empty;

  const LiveStateView.error({
    required this.title,
    this.body,
    this.actionLabel,
    this.onAction,
    super.key,
  }) : kind = StateMessageKind.error,
       icon = AppIcons.alertCircle;

  /// A 403 or a missing page: the lock, what is wrong and one way forward.
  const LiveStateView.noAccess({
    required this.title,
    this.body,
    this.actionLabel,
    this.onAction,
    super.key,
  }) : kind = StateMessageKind.empty,
       icon = AppIcons.lock;

  final StateMessageKind kind;
  final IconData icon;
  final String title;
  final String? body;
  final String? actionLabel;
  final VoidCallback? onAction;

  /// The widest a state's text runs on the iPad pages, centred in all the
  /// room under the page's header (never inside a phone-width column).
  static const double wideMaxWidth = 480;

  @override
  Widget build(BuildContext context) {
    final message = StateMessage(
      kind: kind,
      icon: icon,
      title: title,
      body: body,
      actionLabel: actionLabel,
      onAction: onAction,
    );
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.only(bottom: AppSpaceTokens.s32),
        child: LiveLayout.wide(context)
            ? ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: wideMaxWidth),
                child: message,
              )
            : message,
      ),
    );
  }
}

/// The error state of a screen that failed to load: the title, the shared
/// "check your connection" line and Try Again.
class LiveLoadFailed extends StatelessWidget {
  const LiveLoadFailed({required this.title, required this.onRetry, super.key});

  final String title;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return LiveStateView.error(
      title: title,
      body: l10n.liveErrorBody,
      actionLabel: l10n.liveRetry,
      onAction: onRetry,
    );
  }
}

/// The light page every live and event screen sits on: the inline header with
/// back, the title and an optional trailing action.
class LivePage extends StatelessWidget {
  const LivePage({
    required this.title,
    required this.body,
    this.trailing,
    this.actions = const <Widget>[],
    this.onBack,
    super.key,
  });

  final String title;
  final Widget body;
  final Widget? trailing;
  final List<Widget> actions;
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    final page = AppScreen(
      background: liveGround(context),
      heading: title,
      backLabel: context.l10n.liveBack,
      onBack: onBack ?? () => leaveScreen(context),
      headerAction: trailing,
      body: body,
      actions: actions,
      actionPlacement: AppActionPlacement.endOfContent,
    );
    // The header, chips and rows keep their phone 16 px sides; on the iPad
    // the page insets them so they meet its margin at both sides.
    final inset = LiveLayout.inset(context);
    if (inset <= 0) return page;
    return ColoredBox(
      color: liveGround(context),
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: inset),
        child: page,
      ),
    );
  }
}

/// A grey block of an exact size for a loading layout.
class LiveBar extends StatelessWidget {
  const LiveBar({
    required this.width,
    required this.height,
    this.radius = 8,
    this.round = false,
    super.key,
  });

  final double width;
  final double height;
  final double radius;
  final bool round;

  @override
  Widget build(BuildContext context) => Skeleton.block(
    width: width,
    height: height,
    radius: radius,
    round: round,
  );
}

/// A list screen before it loads: four loading rows.
class LiveRowsSkeleton extends StatelessWidget {
  const LiveRowsSkeleton({super.key});

  @override
  Widget build(BuildContext context) => const Column(
    children: <Widget>[
      SkeletonRow(kind: SkeletonRowKind.person),
      SkeletonRow(kind: SkeletonRowKind.person),
      SkeletonRow(kind: SkeletonRowKind.person),
      SkeletonRow(kind: SkeletonRowKind.person),
    ],
  );
}

/// The chip row before it loads: `ChipRow`'s 48 px band, 20 px sides and 10 px
/// gaps, a chip face high pill for each of [widths].
class LiveChipsSkeleton extends StatelessWidget {
  const LiveChipsSkeleton({required this.widths, super.key});

  final List<double> widths;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: AppLayoutTokens.touchTarget,
    child: Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppLayoutTokens.pageMargin,
      ),
      child: LayoutBuilder(
        builder: (context, box) {
          // As many pills as stand whole in the room, none cut at its edge.
          final shown = <double>[];
          var used = 0.0;
          for (final w in widths) {
            final next = used + (shown.isEmpty ? 0 : AppSpaceTokens.s10) + w;
            if (next > box.maxWidth) break;
            shown.add(w);
            used = next;
          }
          return Row(
            spacing: AppSpaceTokens.s10,
            children: <Widget>[
              for (final w in shown)
                LiveBar(
                  width: w,
                  height: AppChip.faceHeight,
                  radius: AppChip.faceHeight / 2,
                ),
            ],
          );
        },
      ),
    ),
  );
}

/// A section head before it loads: the head's 48 px band, 16 px sides and a
/// title bar.
class LiveSectionHeadSkeleton extends StatelessWidget {
  const LiveSectionHeadSkeleton({this.width = 96, super.key});

  final double width;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 48,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpaceTokens.s16),
      child: Align(
        alignment: AlignmentDirectional.centerStart,
        child: LiveBar(width: width, height: 16),
      ),
    ),
  );
}

/// A seed or served picture as an image provider, or null when empty.
ImageProvider<Object>? livePicture(String url) => seedMediaImageOrNull(url);

/// The RSVP control's value for an event's answer.
ui.Rsvp rsvpToControl(Rsvp value) => switch (value) {
  Rsvp.going => ui.Rsvp.going,
  Rsvp.interested => ui.Rsvp.interested,
  Rsvp.notGoing => ui.Rsvp.notGoing,
};

/// An event's answer for the RSVP control's value.
Rsvp rsvpFromControl(ui.Rsvp value) => switch (value) {
  ui.Rsvp.going => Rsvp.going,
  ui.Rsvp.interested => Rsvp.interested,
  ui.Rsvp.notGoing => Rsvp.notGoing,
};

/// The ground of the live and event pages: white on a phone, the app's grey
/// Ground on an iPad (Figma 419 frames against the iPad frames).
Color liveGround(BuildContext context) {
  final colors = context.appColors;
  return context.windowClass.isCompact ? colors.bgSurface : colors.bgGround;
}
