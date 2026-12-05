import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/date_block.dart';
import 'package:apparule/src/core/ui/media_overlay.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:material_ui/material_ui.dart';

/// EventHeader — the Figma `Event Header` (282:2077): the event cover with
/// a scrim, then the date block, title, the time and venue lines, the host
/// and the going count. The RSVP control sits under it on the Event screen.
class EventHeader extends StatelessWidget {
  const EventHeader({
    required this.title,
    required this.month,
    required this.day,
    required this.timeLine,
    required this.venueLine,
    required this.host,
    this.cover,
    this.goingLabel,
    super.key,
  });

  final String title;
  final String month;
  final String day;
  final String timeLine;
  final String venueLine;
  final String host;
  final String? goingLabel;
  final ImageProvider<Object>? cover;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final type = context.appType;
    Widget line(IconData icon, String text) => Padding(
      padding: const EdgeInsets.only(top: AppSpaceTokens.s4),
      child: Row(
        children: <Widget>[
          Icon(icon, size: 16, color: colors.textSecondary),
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
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        AspectRatio(
          aspectRatio: 393 / 240,
          child: Stack(
            fit: StackFit.expand,
            children: <Widget>[
              AppPhoto(image: cover),
              const MediaOverlay(kind: MediaOverlayKind.fadeBottom),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.all(AppSpaceTokens.s16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  DateBlock(month: month, day: day),
                  const SizedBox(width: AppSpaceTokens.s12),
                  Expanded(
                    child: Text(
                      title,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: type.title.copyWith(color: colors.textPrimary),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppSpaceTokens.s12),
              line(AppIcons.clock, timeLine),
              line(AppIcons.mapPin, venueLine),
              line(AppIcons.user, host),
              if (goingLabel != null) line(AppIcons.users, goingLabel!),
            ],
          ),
        ),
      ],
    );
  }
}
