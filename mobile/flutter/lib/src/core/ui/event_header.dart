import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/language_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/date_block.dart';
import 'package:apparule/src/core/ui/focus_photo.dart';
import 'package:apparule/src/core/ui/skeleton.dart';
import 'package:apparule/src/core/ui/skeleton_parts.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:material_ui/material_ui.dart';

/// EventHeader — the Figma `Event Header` (282:2077): the event cover (the
/// back control sits on it), then the date block beside the title and who
/// hosts it, and the date, venue and going lines.
class EventHeader extends StatelessWidget {
  const EventHeader({
    required this.title,
    required this.month,
    required this.day,
    required this.hostedBy,
    required this.timeLine,
    required this.venueLine,
    this.cover,
    this.goingLabel,
    this.onBack,
    this.backLabel,
    this.onMore,
    this.moreLabel,
    this.moreIcon = AppIcons.more,
    super.key,
  });

  final String title;
  final String month;
  final String day;

  /// `Hosted by Kola Studio`.
  final String hostedBy;
  final String timeLine;
  final String venueLine;
  final String? goingLabel;
  final ImageProvider<Object>? cover;
  final VoidCallback? onBack;
  final String? backLabel;

  /// The ⋯ control over the cover's right edge (Report); none when null.
  final VoidCallback? onMore;
  final String? moreLabel;

  /// The control's glyph; the host's edit pencil swaps it.
  final IconData moreIcon;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: <Widget>[
      AspectRatio(
        aspectRatio: 393 / 220,
        child: EventCover(
          cover: cover,
          onBack: onBack,
          backLabel: backLabel,
          onMore: onMore,
          moreLabel: moreLabel,
          moreIcon: moreIcon,
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(
          AppSpaceTokens.s16,
          AppSpaceTokens.s16,
          AppSpaceTokens.s16,
          0,
        ),
        child: EventHeaderInfo(
          title: title,
          month: month,
          day: day,
          hostedBy: hostedBy,
          timeLine: timeLine,
          venueLine: venueLine,
          goingLabel: goingLabel,
        ),
      ),
    ],
  );
}

/// The event cover with the back and ⋯ controls over it, filling its box:
/// the top of [EventHeader], and on the iPad pages a band across the page.
class EventCover extends StatelessWidget {
  const EventCover({
    this.cover,
    this.onBack,
    this.backLabel,
    this.onMore,
    this.moreLabel,
    this.moreIcon = AppIcons.more,
    super.key,
  });

  final ImageProvider<Object>? cover;
  final VoidCallback? onBack;
  final String? backLabel;
  final VoidCallback? onMore;
  final String? moreLabel;

  /// The control's glyph; the host's edit pencil swaps it.
  final IconData moreIcon;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return Stack(
      fit: StackFit.expand,
      children: <Widget>[
        // The iPad band fills its page or pane from edge to edge, cropped
        // to keep the wearer's head, with no fill or wash beside the photo.
        if (context.windowClass.isCompact)
          AppPhoto(image: cover)
        else
          FocusPhoto(image: cover),
        if (onBack != null)
          PositionedDirectional(
            start: AppSpaceTokens.s8,
            top: 0,
            bottom: 0,
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: Semantics(
                button: true,
                label: backLabel ?? context.l10n.screenBackLabel,
                child: AppTapArea(
                  onPressed: onBack,
                  radius: BorderRadius.circular(context.appRadii.full),
                  semanticLabel: backLabel ?? context.l10n.screenBackLabel,
                  builder: (context, state) => SizedBox(
                    width: 44,
                    height: 44,
                    child: Icon(
                      AppIcons.chevronLeft,
                      size: AppIconTokens.md,
                      color: colors.textOnMedia,
                    ),
                  ),
                ),
              ),
            ),
          ),
        if (onMore != null)
          PositionedDirectional(
            end: AppSpaceTokens.s8,
            top: 0,
            bottom: 0,
            child: Align(
              alignment: AlignmentDirectional.centerEnd,
              child: AppTapArea(
                onPressed: onMore,
                radius: BorderRadius.circular(context.appRadii.full),
                semanticLabel: moreLabel ?? context.l10n.uiAMore,
                builder: (context, state) => SizedBox(
                  width: 44,
                  height: 44,
                  child: Icon(
                    moreIcon,
                    size: AppIconTokens.md,
                    color: colors.textOnMedia,
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// The date block beside the title and who hosts it, then the date, venue
/// and going lines: the lower part of [EventHeader].
class EventHeaderInfo extends StatelessWidget {
  const EventHeaderInfo({
    required this.title,
    required this.month,
    required this.day,
    required this.hostedBy,
    required this.timeLine,
    required this.venueLine,
    this.goingLabel,
    super.key,
  });

  final String title;
  final String month;
  final String day;
  final String hostedBy;
  final String timeLine;
  final String venueLine;
  final String? goingLabel;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final type = context.appType;
    Widget line(IconData icon, String text) => Padding(
      padding: const EdgeInsets.only(top: AppSpaceTokens.s8),
      child: Row(
        children: <Widget>[
          Icon(icon, size: AppIconTokens.small, color: colors.textSecondary),
          const SizedBox(width: AppSpaceTokens.s8),
          Expanded(
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: type.body.copyWith(color: colors.textPrimary),
            ),
          ),
        ],
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            DateBlock(month: month, day: day),
            const SizedBox(width: AppSpaceTokens.s8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    title,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: type.title.copyWith(color: colors.textPrimary),
                  ),
                  Text(
                    hostedBy,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: type.body.copyWith(color: colors.textSecondary),
                  ),
                ],
              ),
            ),
          ],
        ),
        line(AppIcons.calendar, timeLine),
        line(AppIcons.mapPin, venueLine),
        if (goingLabel != null) line(AppIcons.users, goingLabel!),
      ],
    );
  }
}

/// [EventHeader] before it loads: the 393:220 cover, the date block's 52 x 56
/// box beside a title bar and the host line, and the three icon lines.
class EventHeaderSkeleton extends StatelessWidget {
  const EventHeaderSkeleton({super.key});

  @override
  Widget build(BuildContext context) => const Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: <Widget>[
      AspectRatio(aspectRatio: 393 / 220, child: SkeletonFill()),
      Padding(
        padding: EdgeInsets.fromLTRB(
          AppSpaceTokens.s16,
          AppSpaceTokens.s16,
          AppSpaceTokens.s16,
          0,
        ),
        child: EventHeaderInfoSkeleton(),
      ),
    ],
  );
}

/// [EventHeaderInfo] before it loads, as tall as the text it stands for.
class EventHeaderInfoSkeleton extends StatelessWidget {
  const EventHeaderInfoSkeleton({this.goingLine = true, super.key});

  final bool goingLine;

  @override
  Widget build(BuildContext context) {
    final type = context.appType;
    final scale = MediaQuery.textScalerOf(context);
    Widget line(double width) => Padding(
      padding: const EdgeInsets.only(top: AppSpaceTokens.s8),
      child: Row(
        children: <Widget>[
          const Skeleton.block(
            width: AppIconTokens.small,
            height: AppIconTokens.small,
            radius: 4,
          ),
          const SizedBox(width: AppSpaceTokens.s8),
          Expanded(
            child: SkeletonTextBar(style: type.body, width: width),
          ),
        ],
      ),
    );
    return ExcludeSemantics(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              SizedBox(
                width: scale.scale(52),
                height: scale.scale(56),
                child: const Center(
                  child: Skeleton.block(width: 32, height: 40, radius: 6),
                ),
              ),
              const SizedBox(width: AppSpaceTokens.s8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    SkeletonTextBar(style: type.title, width: 220),
                    SkeletonTextBar(style: type.body, width: 140),
                  ],
                ),
              ),
            ],
          ),
          line(200),
          line(160),
          if (goingLine) line(180),
        ],
      ),
    );
  }
}
