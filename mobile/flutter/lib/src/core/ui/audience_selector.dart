import 'package:apparule/src/core/theme/tokens/language_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:material_ui/material_ui.dart';

/// The Figma `Audience Selector` Selected axis (285:3469).
enum AdAudience { everyone, followers, interests }

/// AudienceSelector — the Figma `Audience Selector` (285:3469): three
/// radio cards (Everyone, Followers, Interests), each with a one line
/// description. Choosing Interests reveals the interest chips the Ads
/// area draws under it.
class AudienceSelector extends StatelessWidget {
  const AudienceSelector({
    required this.selected,
    required this.onChanged,
    required this.labels,
    required this.descriptions,
    super.key,
  });

  final AdAudience selected;
  final ValueChanged<AdAudience> onChanged;
  final Map<AdAudience, String> labels;
  final Map<AdAudience, String> descriptions;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final type = context.appType;
    return Column(
      children: <Widget>[
        for (final audience in AdAudience.values) ...<Widget>[
          if (audience != AdAudience.everyone)
            const SizedBox(height: AppSpaceTokens.s8),
          AppTapArea(
            onPressed: () => onChanged(audience),
            radius: BorderRadius.circular(context.appRadii.md),
            semanticLabel: labels[audience],
            selected: audience == selected,
            builder: (context, state) => Container(
              constraints: const BoxConstraints(minHeight: 68),
              padding: const EdgeInsets.all(AppSpaceTokens.s12),
              decoration: BoxDecoration(
                color: audience == selected
                    ? colors.accentTint
                    : colors.bgSurface,
                borderRadius: BorderRadius.circular(context.appRadii.md),
                border: Border.all(
                  color: audience == selected
                      ? colors.accentDefault
                      : colors.lineHairline,
                ),
              ),
              child: Row(
                children: <Widget>[
                  Container(
                    width: 22,
                    height: 22,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: audience == selected ? colors.accentDefault : null,
                      border: Border.all(
                        color: audience == selected
                            ? colors.accentDefault
                            : colors.lineStrong,
                        width: 1.5,
                      ),
                    ),
                    child: audience == selected
                        ? Icon(
                            AppIcons.check,
                            size: AppIconTokens.tiny,
                            color: colors.textOnAccent,
                          )
                        : null,
                  ),
                  const SizedBox(width: AppSpaceTokens.s12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          labels[audience] ?? '',
                          style: type.bodyStrong.copyWith(
                            color: colors.textPrimary,
                          ),
                        ),
                        Text(
                          descriptions[audience] ?? '',
                          style: type.caption.copyWith(
                            color: colors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }
}
