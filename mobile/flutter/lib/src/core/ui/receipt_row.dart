import 'package:apparule/src/core/theme/tokens/language_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:material_ui/material_ui.dart';

/// ReceiptRow — the Figma `Receipt Row` (285:3407): one ad payment, a
/// receipt glyph, the campaign, the date and the amount. The date and
/// the amount equal the campaign's payment and budget.
class ReceiptRow extends StatelessWidget {
  const ReceiptRow({
    required this.title,
    required this.date,
    required this.amount,
    required this.onPressed,
    super.key,
  });

  final String title;
  final String date;
  final String amount;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final type = context.appType;
    return AppTapArea(
      onPressed: onPressed,
      radius: BorderRadius.circular(context.appRadii.md),
      semanticLabel: '$title, $date, $amount',
      builder: (context, state) => ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 64),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpaceTokens.s16,
            vertical: AppSpaceTokens.s8,
          ),
          child: Row(
            children: <Widget>[
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: colors.accentTint,
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  AppIcons.receipt,
                  size: AppIconTokens.sm,
                  color: colors.accentPressed,
                ),
              ),
              const SizedBox(width: AppSpaceTokens.s12),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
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
                    Text(
                      date,
                      style: type.caption.copyWith(color: colors.textSecondary),
                    ),
                  ],
                ),
              ),
              Text(
                amount,
                style: type.countLarge.copyWith(
                  color: colors.textPrimary,
                  fontFeatures: const <FontFeature>[
                    FontFeature.tabularFigures(),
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
