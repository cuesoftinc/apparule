import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/avatar.dart';
import 'package:apparule/src/core/ui/badge.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:material_ui/material_ui.dart';

/// SharedLookCard — the Figma `Shared Look Card` (278:1588): a look shared
/// in a chat. A 180 x 320 card with the look full bleed, the designer's
/// avatar and name top left over a scrim, and the look's name with its
/// price (and the fit badge when the look fits) bottom left over a scrim.
/// The whole card opens the look. It is the body of a Shared Look
/// `MessageBubble`.
class SharedLookCard extends StatelessWidget {
  const SharedLookCard({
    required this.title,
    required this.price,
    required this.authorName,
    required this.image,
    required this.onOpen,
    this.authorImage,
    this.fitLabel,
    super.key,
  });

  final String title;

  /// The price through `formatMoney`, or the on-request wording.
  final String price;
  final String authorName;
  final ImageProvider<Object>? image;
  final ImageProvider<Object>? authorImage;

  /// "Fits You" when the look fits the viewer's measurements.
  final String? fitLabel;
  final VoidCallback? onOpen;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final type = context.appType;
    final radius = BorderRadius.circular(context.appRadii.xl);
    return AppTapArea(
      onPressed: onOpen,
      radius: radius,
      semanticLabel: '$title, $price, $authorName',
      builder: (context, state) => ClipRRect(
        borderRadius: radius,
        child: SizedBox(
          width: 180,
          height: 320,
          child: Stack(
            fit: StackFit.expand,
            children: <Widget>[
              AppPhoto(image: image),
              Positioned(
                left: 0,
                right: 0,
                top: 0,
                height: 120,
                child: Opacity(
                  opacity: 0.85,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: <Color>[
                          colors.overlayScrim,
                          colors.overlayScrim.withValues(alpha: 0),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                height: 150,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.bottomCenter,
                      end: Alignment.topCenter,
                      colors: <Color>[
                        colors.overlayScrim,
                        colors.overlayScrimMid,
                        colors.overlayScrim.withValues(alpha: 0),
                      ],
                      stops: const <double>[0, 0.35, 1],
                    ),
                  ),
                ),
              ),
              PositionedDirectional(
                start: AppSpaceTokens.s12,
                top: AppSpaceTokens.s12,
                child: Row(
                  spacing: AppSpaceTokens.s8,
                  children: <Widget>[
                    Avatar(
                      name: authorName,
                      size: AvatarSize.xs,
                      image: authorImage,
                    ),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 120),
                      child: Text(
                        authorName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: type.label.copyWith(color: colors.textOnMedia),
                      ),
                    ),
                  ],
                ),
              ),
              PositionedDirectional(
                start: AppSpaceTokens.s12,
                bottom: AppSpaceTokens.s12,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: AppSpaceTokens.s4,
                  children: <Widget>[
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 156),
                      child: Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: type.bodyStrong.copyWith(
                          color: colors.textOnMedia,
                        ),
                      ),
                    ),
                    Row(
                      spacing: AppSpaceTokens.s8,
                      children: <Widget>[
                        Text(
                          price,
                          style: type.label.copyWith(color: colors.textOnMedia),
                        ),
                        if (fitLabel != null)
                          AppBadge(
                            label: fitLabel!,
                            kind: AppBadgeKind.fitsYou,
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
