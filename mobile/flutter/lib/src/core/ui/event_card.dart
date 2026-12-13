import 'package:apparule/src/core/theme/tokens/language_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/date_block.dart';
import 'package:apparule/src/core/ui/focus_photo.dart';
import 'package:apparule/src/core/ui/reel_grid_tile.dart'
    show portraitCardAspect;
import 'package:apparule/src/core/ui/skeleton.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:material_ui/material_ui.dart';

/// The Figma `Social Event Card` Layout axis (282:1992).
enum EventCardLayout { large, row }

/// EventCard — the Figma `Social Event Card` set (282:1992). Large: the cover
/// with the date block on it, then the title, "Venue · date" and the going
/// count beside an optional [trailing] control (the RSVP pills); Row: the
/// date block, the title, the meta line and the going count, with the cover as
/// a 56 px thumbnail at the end. Dates and counts arrive formatted from the
/// clock.
class EventCard extends StatelessWidget {
  const EventCard({
    required this.title,
    required this.month,
    required this.day,
    required this.meta,
    required this.onPressed,
    this.layout = EventCardLayout.large,
    this.cover,
    this.goingLabel,
    this.trailing,
    this.selected = false,
    super.key,
  });

  final EventCardLayout layout;
  final String title;
  final String month;
  final String day;
  final String meta;
  final String? goingLabel;
  final ImageProvider<Object>? cover;
  final VoidCallback? onPressed;

  /// Large: a control at the end of the going line (the RSVP pills).
  final Widget? trailing;

  /// The event open in the detail pane beside the list: marked with
  /// [AppSelectedPlate].
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final type = context.appType;
    final radius = BorderRadius.circular(context.appRadii.lg);
    final going = goingLabel == null
        ? null
        : Text(
            goingLabel!,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: type.caption.copyWith(color: colors.textSecondary),
          );
    // The iPad grids give a row two lines, so the title and the whole
    // "Venue, City · Day" line show; the phone row keeps one line each.
    final lines = _rowLines(context);
    if (layout == EventCardLayout.row) {
      return AppTapArea(
        onPressed: onPressed,
        radius: radius,
        semanticLabel: '$title, $day $month, $meta',
        selected: selected,
        builder: (context, state) => AppSelectedPlate(
          selected: selected,
          outset: const EdgeInsets.symmetric(horizontal: AppSpaceTokens.s8),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: AppSpaceTokens.s8),
            child: Row(
              children: <Widget>[
                DateBlock(month: month, day: day),
                const SizedBox(width: AppSpaceTokens.s8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        title,
                        maxLines: lines,
                        overflow: TextOverflow.ellipsis,
                        style: type.bodyStrong.copyWith(
                          color: colors.textPrimary,
                        ),
                      ),
                      Text(
                        meta,
                        maxLines: lines,
                        overflow: TextOverflow.ellipsis,
                        style: type.caption.copyWith(
                          color: colors.textSecondary,
                        ),
                      ),
                      ?going,
                    ],
                  ),
                ),
                const SizedBox(width: AppSpaceTokens.s12),
                SizedBox(
                  width: 56,
                  height: 56,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(context.appRadii.md),
                    child: AppPhoto(image: cover),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }
    return AppTapArea(
      onPressed: onPressed,
      radius: radius,
      semanticLabel: '$title, $day $month, $meta',
      selected: selected,
      builder: (context, state) => AppSelectedPlate(
        selected: selected,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Stack(
              children: <Widget>[
                ClipRRect(
                  borderRadius: radius,
                  child: AspectRatio(
                    aspectRatio: portraitCardAspect,
                    child: context.windowClass.isCompact
                        ? AppPhoto(image: cover)
                        : FocusPhoto(image: cover),
                  ),
                ),
                PositionedDirectional(
                  start: AppSpaceTokens.s12,
                  top: AppSpaceTokens.s12,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: colors.bgSurface,
                      borderRadius: BorderRadius.circular(context.appRadii.md),
                    ),
                    child: DateBlock(month: month, day: day),
                  ),
                ),
              ],
            ),
            Padding(
              padding: cardTextPadding,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: type.heading.copyWith(color: colors.textPrimary),
                  ),
                  const SizedBox(height: AppSpaceTokens.s4),
                  Text(
                    meta,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: type.caption.copyWith(color: colors.textSecondary),
                  ),
                  if (going != null || trailing != null)
                    Padding(
                      padding: const EdgeInsets.only(top: AppSpaceTokens.s8),
                      // Large text stacks the RSVP pills under the count.
                      child: MediaQuery.textScalerOf(context).scale(10) > 13
                          ? Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              spacing: AppSpaceTokens.s8,
                              children: <Widget>[?going, ?trailing],
                            )
                          : Row(
                              children: <Widget>[
                                Expanded(
                                  child: going ?? const SizedBox.shrink(),
                                ),
                                ?trailing,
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

/// FashionWeekCard — the Figma `Fashion Week Card` (282:2044): the cover, the
/// week's name, "City · date range" and a footer with how many runways and
/// events it holds and the [actionLabel] with a chevron. The date range and
/// counts arrive formatted.
class FashionWeekCard extends StatelessWidget {
  const FashionWeekCard({
    required this.name,
    required this.range,
    required this.place,
    required this.onPressed,
    this.cover,
    this.eventsLabel,
    this.actionLabel,
    this.selected = false,
    super.key,
  });

  final String name;
  final String range;
  final String place;
  final String? eventsLabel;
  final String? actionLabel;
  final ImageProvider<Object>? cover;
  final VoidCallback? onPressed;

  /// The week open in the detail pane beside the list.
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final type = context.appType;
    final radius = BorderRadius.circular(context.appRadii.lg);
    final wide = !context.windowClass.isCompact;
    final meta = place.isEmpty ? range : '$place · $range';
    Widget content(BuildContext context) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        ClipRRect(
          borderRadius: radius,
          child: AspectRatio(
            aspectRatio: portraitCardAspect,
            child: wide ? FocusPhoto(image: cover) : AppPhoto(image: cover),
          ),
        ),
        Padding(
          padding: cardTextPadding,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                name,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: type.heading.copyWith(color: colors.textPrimary),
              ),
              const SizedBox(height: AppSpaceTokens.s4),
              Text(
                meta,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: type.caption.copyWith(color: colors.textSecondary),
              ),
              if (eventsLabel != null || actionLabel != null)
                Padding(
                  padding: const EdgeInsets.only(top: AppSpaceTokens.s12),
                  // Large text in a narrow pane: the action moves under the
                  // events line instead of running past the card.
                  child: OverflowBar(
                    alignment: MainAxisAlignment.spaceBetween,
                    spacing: AppSpaceTokens.s8,
                    overflowSpacing: AppSpaceTokens.s4,
                    children: <Widget>[
                      Text(
                        eventsLabel ?? '',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: type.caption.copyWith(
                          color: colors.textSecondary,
                        ),
                      ),
                      if (actionLabel != null)
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            Flexible(
                              child: Text(
                                actionLabel!,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: type.label.copyWith(
                                  color: colors.textPrimary,
                                ),
                              ),
                            ),
                            const SizedBox(width: AppSpaceTokens.s4),
                            Icon(
                              AppIcons.chevronRight,
                              size: AppIconTokens.small,
                              color: colors.textPrimary,
                            ),
                          ],
                        ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ],
    );
    // A week's own iPad page shows the card as its head, with nothing to
    // tap; the phone keeps its drawing unchanged.
    if (onPressed == null && wide) {
      return content(context);
    }
    return AppTapArea(
      onPressed: onPressed,
      radius: radius,
      semanticLabel: '$name, $meta',
      selected: selected,
      builder: (context, state) =>
          AppSelectedPlate(selected: selected, child: content(context)),
    );
  }
}

/// How many lines a row's title and meta may take: one on the phone, two on
/// the iPad grids. The row and its skeleton share it.
int _rowLines(BuildContext context) => context.windowClass.isCompact ? 1 : 2;

/// The text block under a card's cover: the cards and their skeletons.
const EdgeInsets cardTextPadding = EdgeInsets.fromLTRB(
  AppSpaceTokens.s4,
  AppSpaceTokens.s12,
  AppSpaceTokens.s4,
  0,
);

/// EventCardSkeleton — the large [EventCard] before it loads: the same 3:4
/// cover and text block, a bar for the title, the place and the going line
/// each as tall as the text it stands for, and the RSVP control's height.
class EventCardSkeleton extends StatelessWidget {
  const EventCardSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    final type = context.appType;
    return _CardSkeleton(
      title: _SkeletonLine(style: type.heading, width: 200),
      meta: _SkeletonLine(style: type.caption, width: 120),
      footer: Row(
        children: <Widget>[
          Expanded(
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: _SkeletonLine(style: type.caption, width: 90),
            ),
          ),
          // The RSVP pills: 32 px high inside their 44 px touch target.
          SizedBox(
            height: 44,
            child: Center(
              child: Skeleton.block(
                width: 150,
                height: 32,
                radius: context.appRadii.pill,
              ),
            ),
          ),
        ],
      ),
      footerGap: AppSpaceTokens.s8,
    );
  }
}

/// FashionWeekCardSkeleton — a [FashionWeekCard] before it loads: the same
/// 3:4 cover and text block, a bar for the name, the dates and the footer
/// line each as tall as the text it stands for.
class FashionWeekCardSkeleton extends StatelessWidget {
  const FashionWeekCardSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    final type = context.appType;
    return _CardSkeleton(
      title: _SkeletonLine(style: type.heading, width: 220),
      meta: _SkeletonLine(style: type.caption, width: 160),
      // The loaded footer's overflow bar: the two bars share a line where the
      // card is wide enough and stack where it is not, as the texts do.
      footer: OverflowBar(
        alignment: MainAxisAlignment.spaceBetween,
        spacing: AppSpaceTokens.s8,
        overflowSpacing: AppSpaceTokens.s4,
        children: <Widget>[
          _SkeletonLine(style: type.caption, width: 240),
          _SkeletonLine(style: type.label, width: 120),
        ],
      ),
      footerGap: AppSpaceTokens.s12,
    );
  }
}

class _CardSkeleton extends StatelessWidget {
  const _CardSkeleton({
    required this.title,
    required this.meta,
    required this.footer,
    required this.footerGap,
  });

  final Widget title;
  final Widget meta;
  final Widget footer;
  final double footerGap;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: <Widget>[
      AspectRatio(
        aspectRatio: portraitCardAspect,
        child: SkeletonFill(radius: context.appRadii.lg),
      ),
      Padding(
        padding: cardTextPadding,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            title,
            const SizedBox(height: AppSpaceTokens.s4),
            meta,
            Padding(
              padding: EdgeInsets.only(top: footerGap),
              child: footer,
            ),
          ],
        ),
      ),
    ],
  );
}

/// A bar standing in for one line of text in [style]: as tall as that line
/// at the current text size, [width] wide.
class _SkeletonLine extends StatelessWidget {
  const _SkeletonLine({required this.style, required this.width});

  final TextStyle style;
  final double width;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: width,
    child: Stack(
      children: <Widget>[
        Visibility(
          visible: false,
          maintainSize: true,
          maintainAnimation: true,
          maintainState: true,
          child: Text('\u00A0', maxLines: 1, style: style),
        ),
        const Positioned.fill(
          top: AppSpaceTokens.s2,
          bottom: AppSpaceTokens.s2,
          child: SkeletonFill(radius: AppSpaceTokens.s4),
        ),
      ],
    ),
  );
}

/// EventRowSkeleton — the [EventCardLayout.row] [EventCard] before it
/// loads: the date block, three lines each as tall as its text and the 56 px
/// cover, with the row's own padding.
class EventRowSkeleton extends StatelessWidget {
  const EventRowSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    final scale = MediaQuery.textScalerOf(context);
    final type = context.appType;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpaceTokens.s8),
      child: Row(
        children: <Widget>[
          Skeleton.block(
            width: scale.scale(52),
            height: scale.scale(56),
            radius: context.appRadii.md,
          ),
          const SizedBox(width: AppSpaceTokens.s8),
          Expanded(
            child: LayoutBuilder(
              builder: (context, cell) => Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  _SkeletonLine(
                    style: type.bodyStrong,
                    width: cell.maxWidth * 0.8,
                  ),
                  _SkeletonLine(
                    style: type.caption,
                    width: cell.maxWidth * 0.6,
                  ),
                  _SkeletonLine(
                    style: type.caption,
                    width: cell.maxWidth * 0.4,
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: AppSpaceTokens.s12),
          Skeleton.block(width: 56, height: 56, radius: context.appRadii.md),
        ],
      ),
    );
  }
}

/// The mark of the event or week open in the detail pane beside its list
/// (the iPad Events and Fashion Weeks list-and-detail): the Surface card
/// with its hairline drawn [outset] around the item, on the list pane's
/// Ground. Nothing is drawn when not [selected], and the item keeps its
/// size either way.
class AppSelectedPlate extends StatelessWidget {
  const AppSelectedPlate({
    required this.selected,
    required this.child,
    this.outset = const EdgeInsets.all(AppSpaceTokens.s8),
    super.key,
  });

  final bool selected;
  final Widget child;
  final EdgeInsets outset;

  @override
  Widget build(BuildContext context) {
    if (!selected) return child;
    final colors = context.appColors;
    return Stack(
      clipBehavior: Clip.none,
      children: <Widget>[
        PositionedDirectional(
          start: -outset.left,
          top: -outset.top,
          end: -outset.right,
          bottom: -outset.bottom,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: colors.bgSurface,
              border: Border.all(color: colors.lineHairline),
              borderRadius: BorderRadius.circular(context.appRadii.lg),
            ),
          ),
        ),
        child,
      ],
    );
  }
}
