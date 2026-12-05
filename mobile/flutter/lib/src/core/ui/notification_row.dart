import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/avatar.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:material_ui/material_ui.dart';

/// The Figma `Notification Row` Kind axis (527:4787), plus the D82 kinds
/// that draw with the same row.
enum NotificationRowKind {
  like(AppIcons.heart),
  comment(AppIcons.comment),
  follow(AppIcons.userPlus),
  storyReply(AppIcons.messages),
  eventReminder(AppIcons.calendar),
  liveStarted(AppIcons.radio),
  message(AppIcons.messages),
  messageRequest(AppIcons.messages),
  adReview(AppIcons.megaphone),
  adBudgetUsed(AppIcons.wallet),
  adEnded(AppIcons.megaphone),
  order(AppIcons.bag);

  const NotificationRowKind(this.icon);

  final IconData icon;
}

/// NotificationRow — the Figma `Notification Row` set (527:4787): a 44 px
/// avatar with the kind glyph badge, the sentence (the actor in Body
/// Strong), the age, an optional trailing media thumb and the unread dot.
class NotificationRow extends StatelessWidget {
  const NotificationRow({
    required this.kind,
    required this.actor,
    required this.message,
    required this.age,
    required this.image,
    required this.onPressed,
    this.unread = false,
    this.thumb,
    super.key,
  });

  final NotificationRowKind kind;
  final String actor;
  final String message;
  final String age;
  final ImageProvider<Object>? image;
  final bool unread;

  /// The post, reel or look this is about.
  final ImageProvider<Object>? thumb;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final type = context.appType;
    return AppTapArea(
      onPressed: onPressed,
      radius: BorderRadius.circular(context.appRadii.md),
      semanticLabel: '$actor $message, $age',
      builder: (context, state) => ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 72),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpaceTokens.s16,
            vertical: AppSpaceTokens.s8,
          ),
          child: Row(
            children: <Widget>[
              SizedBox.square(
                dimension: 48,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: <Widget>[
                    Avatar(name: actor, image: image),
                    Positioned(
                      right: -2,
                      bottom: -2,
                      child: Container(
                        width: 20,
                        height: 20,
                        decoration: BoxDecoration(
                          color: colors.accentDefault,
                          shape: BoxShape.circle,
                          border: Border.all(color: colors.bgSurface, width: 2),
                        ),
                        child: Icon(
                          kind.icon,
                          size: 10,
                          color: colors.textOnAccent,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: AppSpaceTokens.s12),
              Expanded(
                child: Text.rich(
                  TextSpan(
                    children: <InlineSpan>[
                      TextSpan(
                        text: actor,
                        style: type.bodyStrong.copyWith(
                          color: colors.textPrimary,
                        ),
                      ),
                      TextSpan(text: ' $message '),
                      TextSpan(
                        text: age,
                        style: type.caption.copyWith(
                          color: colors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: type.body.copyWith(color: colors.textPrimary),
                ),
              ),
              if (thumb != null) ...<Widget>[
                const SizedBox(width: AppSpaceTokens.s12),
                AppPhoto(
                  image: thumb,
                  width: 44,
                  height: 44,
                  radius: context.appRadii.sm,
                ),
              ],
              if (unread) ...<Widget>[
                const SizedBox(width: AppSpaceTokens.s8),
                Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    color: colors.accentDefault,
                    shape: BoxShape.circle,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
