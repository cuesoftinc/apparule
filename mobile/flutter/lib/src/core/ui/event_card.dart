import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/date_block.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:material_ui/material_ui.dart';

/// The Figma `Social Event Card` Layout axis (282:1992).
enum EventCardLayout { large, row }

/// EventCard — the Figma `Social Event Card` set (282:1992). Large: the
/// cover, then the date block, title, "Venue · City" and the going count;
/// Row: the date block, the title and the meta line. Dates and counts
/// arrive formatted from the sample clock.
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

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final type = context.appType;
    final radius = BorderRadius.circular(context.appRadii.lg);
    final text = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisAlignment: MainAxisAlignment.center,
      children: <Widget>[
        Text(
          title,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: type.bodyStrong.copyWith(color: colors.textPrimary),
        ),
        Text(
          meta,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: type.caption.copyWith(color: colors.textSecondary),
        ),
        if (goingLabel != null)
          Row(
            children: <Widget>[
              Icon(AppIcons.users, size: 14, color: colors.textSecondary),
              const SizedBox(width: 4),
              Text(
                goingLabel!,
                style: type.caption.copyWith(color: colors.textSecondary),
              ),
            ],
          ),
      ],
    );
    return AppTapArea(
      onPressed: onPressed,
      radius: radius,
      semanticLabel: '$title, $day $month, $meta',
      builder: (context, state) {
        if (layout == EventCardLayout.row) {
          return SizedBox(
            height: 72,
            child: Row(
              children: <Widget>[
                DateBlock(month: month, day: day),
                const SizedBox(width: AppSpaceTokens.s12),
                Expanded(child: text),
                Icon(
                  AppIcons.chevronRight,
                  size: 20,
                  color: colors.textSecondary,
                ),
              ],
            ),
          );
        }
        return DecoratedBox(
          decoration: BoxDecoration(
            color: colors.bgSurface,
            borderRadius: radius,
            border: Border.all(color: colors.lineHairline),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              ClipRRect(
                borderRadius: BorderRadius.vertical(top: radius.topLeft),
                child: AspectRatio(
                  aspectRatio: 361 / 180,
                  child: AppPhoto(image: cover),
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(AppSpaceTokens.s12),
                child: Row(
                  children: <Widget>[
                    DateBlock(month: month, day: day),
                    const SizedBox(width: AppSpaceTokens.s12),
                    Expanded(child: text),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// FashionWeekCard — the Figma `Fashion Week Card` (282:2044): a cover
/// with the week's name, its date range and city, and how many events
/// it holds. The date range arrives formatted.
class FashionWeekCard extends StatelessWidget {
  const FashionWeekCard({
    required this.name,
    required this.range,
    required this.place,
    required this.onPressed,
    this.cover,
    this.eventsLabel,
    super.key,
  });

  final String name;
  final String range;
  final String place;
  final String? eventsLabel;
  final ImageProvider<Object>? cover;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final type = context.appType;
    final radius = BorderRadius.circular(context.appRadii.lg);
    return AppTapArea(
      onPressed: onPressed,
      radius: radius,
      semanticLabel: '$name, $range, $place',
      builder: (context, state) => DecoratedBox(
        decoration: BoxDecoration(
          color: colors.bgSurface,
          borderRadius: radius,
          border: Border.all(color: colors.lineHairline),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            ClipRRect(
              borderRadius: BorderRadius.vertical(top: radius.topLeft),
              child: AspectRatio(
                aspectRatio: 361 / 140,
                child: AppPhoto(image: cover),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(AppSpaceTokens.s12),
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
                  Row(
                    children: <Widget>[
                      Icon(
                        AppIcons.calendar,
                        size: 14,
                        color: colors.textSecondary,
                      ),
                      const SizedBox(width: 4),
                      Flexible(
                        child: Text(
                          range,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: type.caption.copyWith(
                            color: colors.textSecondary,
                          ),
                        ),
                      ),
                      const SizedBox(width: AppSpaceTokens.s12),
                      Icon(
                        AppIcons.mapPin,
                        size: 14,
                        color: colors.textSecondary,
                      ),
                      const SizedBox(width: 4),
                      Flexible(
                        child: Text(
                          place,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: type.caption.copyWith(
                            color: colors.textSecondary,
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (eventsLabel != null)
                    Text(
                      eventsLabel!,
                      style: type.label.copyWith(color: colors.accentPressed),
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
