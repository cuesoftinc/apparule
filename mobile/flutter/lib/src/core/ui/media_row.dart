import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:material_ui/material_ui.dart';

/// MediaRow — the Figma `Media Row` (625:24382): a 56 px thumb with a
/// title and a line under it and an optional trailing widget; the row of a
/// look in a picker or a sheet.
class MediaRow extends StatelessWidget {
  const MediaRow({
    required this.image,
    required this.title,
    required this.onPressed,
    this.subtitle,
    this.trailing,
    super.key,
  });

  final ImageProvider<Object>? image;
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final type = context.appType;
    return AppTapArea(
      onPressed: onPressed,
      radius: BorderRadius.circular(context.appRadii.md),
      semanticLabel: subtitle == null ? title : '$title, $subtitle',
      builder: (context, state) => SizedBox(
        height: 80,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpaceTokens.s16,
            vertical: AppSpaceTokens.s12,
          ),
          child: Row(
            children: <Widget>[
              AppPhoto(
                image: image,
                width: 56,
                height: 56,
                radius: context.appRadii.md,
              ),
              const SizedBox(width: AppSpaceTokens.s12),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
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
                    if (subtitle != null)
                      Text(
                        subtitle!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: type.caption.copyWith(
                          color: colors.textSecondary,
                        ),
                      ),
                  ],
                ),
              ),
              ?trailing,
            ],
          ),
        ),
      ),
    );
  }
}
