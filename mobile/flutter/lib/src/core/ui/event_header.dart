import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/language_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/date_block.dart';
import 'package:apparule/src/core/ui/focus_photo.dart';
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
