import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/language_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/avatar.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:material_ui/material_ui.dart';

/// RequestBanner — the Figma `Request Banner` (278:1463): the strip under a
/// message request. Who wants to talk (avatar, name and how you are
/// connected), the line about links and images being held, the line that
/// declining mutes the person for 30 days, and Accept and Decline side by
/// side. A hairline on top, the surface ground and 28 below for the home
/// indicator.
class RequestBanner extends StatelessWidget {
  const RequestBanner({
    required this.title,
    required this.onAccept,
    required this.onDecline,
    this.image,
    this.subtitle,
    this.held,
    this.note,
    this.acceptLabel,
    this.declineLabel,
    super.key,
  });

  final String title;
  final ImageProvider<Object>? image;
  final String? subtitle;
  final String? held;
  final String? note;
  final String? acceptLabel;
  final String? declineLabel;
  final VoidCallback? onAccept;
  final VoidCallback? onDecline;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final type = context.appType;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.bgSurface,
        border: Border(top: BorderSide(color: colors.lineHairline)),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          AppSpaceTokens.s16,
          AppSpaceTokens.s16,
          AppSpaceTokens.s16,
          AppSpaceTokens.s28,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: AppSpaceTokens.s12,
          children: <Widget>[
            Row(
              spacing: AppSpaceTokens.s12,
              children: <Widget>[
                Avatar(name: title, image: image),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: type.bodyStrong.copyWith(
                          color: colors.textPrimary,
                        ),
                      ),
                      const SizedBox(height: AppSpaceTokens.s2),
                      Text(
                        subtitle ?? context.l10n.chatRequestNote,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: type.caption.copyWith(
                          color: colors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: AppSpaceTokens.s4,
              children: <Widget>[
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: AppSpaceTokens.s8,
                  children: <Widget>[
                    Icon(
                      AppIcons.lock,
                      size: AppIconTokens.small,
                      color: colors.textSecondary,
                    ),
                    Expanded(
                      child: Text(
                        held ?? context.l10n.chatRequestHeld,
                        style: type.caption.copyWith(
                          color: colors.textSecondary,
                        ),
                      ),
                    ),
                  ],
                ),
                Text(
                  note ?? context.l10n.chatRequestDecline,
                  style: type.caption.copyWith(color: colors.textSecondary),
                ),
              ],
            ),
            Row(
              spacing: AppSpaceTokens.s8,
              children: <Widget>[
                Expanded(
                  child: Button(
                    label: acceptLabel ?? context.l10n.chatRequestAccept,
                    onPressed: onAccept,
                    expand: true,
                  ),
                ),
                Expanded(
                  child: Button(
                    label:
                        declineLabel ?? context.l10n.chatRequestDeclineAction,
                    onPressed: onDecline,
                    kind: ButtonKind.secondary,
                    expand: true,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
