import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/badge.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:material_ui/material_ui.dart';

/// The seven statuses the Figma `Campaign Row` draws (285:3022), plus
/// Draft (the Badge set draws it).
enum CampaignRowStatus {
  draft(AppBadgeKind.draft),
  inReview(AppBadgeKind.inReview),
  rejected(AppBadgeKind.rejected),
  scheduled(AppBadgeKind.scheduled),
  active(AppBadgeKind.active),
  paused(AppBadgeKind.paused),
  budgetUsed(AppBadgeKind.budgetUsed),
  ended(AppBadgeKind.ended);

  const CampaignRowStatus(this.badge);

  final AppBadgeKind badge;
}

/// CampaignRow — the Figma `Campaign Row` set (285:3022): a 72 px Ads
/// Manager row. The creative thumb, the name, a status badge with
/// "spent of budget" (money through `formatMoney`, passed in) and a
/// chevron.
class CampaignRow extends StatelessWidget {
  const CampaignRow({
    required this.name,
    required this.status,
    required this.statusLabel,
    required this.image,
    required this.onPressed,
    this.spendLine,
    super.key,
  });

  final String name;
  final CampaignRowStatus status;
  final String statusLabel;
  final String? spendLine;
  final ImageProvider<Object>? image;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final type = context.appType;
    return AppTapArea(
      onPressed: onPressed,
      radius: BorderRadius.circular(context.appRadii.md),
      semanticLabel:
          '$name, $statusLabel${spendLine == null ? '' : ', $spendLine'}',
      builder: (context, state) => ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 72),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpaceTokens.s16,
            vertical: AppSpaceTokens.s8,
          ),
          child: Row(
            children: <Widget>[
              AppPhoto(
                image: image,
                width: 48,
                height: 56,
                radius: context.appRadii.sm,
              ),
              const SizedBox(width: AppSpaceTokens.s12),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: type.bodyStrong.copyWith(
                        color: colors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: AppSpaceTokens.s4),
                    LayoutBuilder(
                      builder: (context, line) => Row(
                        children: <Widget>[
                          // Never wider than the line: at large text the
                          // badge ellipsizes instead of overflowing.
                          ConstrainedBox(
                            constraints: BoxConstraints(
                              maxWidth: spendLine == null
                                  ? line.maxWidth
                                  : line.maxWidth - AppSpaceTokens.s8,
                            ),
                            child: AppBadge(
                              label: statusLabel,
                              kind: status.badge,
                            ),
                          ),
                          if (spendLine != null) ...<Widget>[
                            const SizedBox(width: AppSpaceTokens.s8),
                            Flexible(
                              child: Text(
                                spendLine!,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: type.caption.copyWith(
                                  color: colors.textSecondary,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              Icon(
                AppIcons.chevronRight,
                size: 20,
                color: colors.textSecondary,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
