import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/chip.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/core/utils/money.dart';
import 'package:apparule/src/features/ads/presentation/iap_providers.dart';
import 'package:flutter/widgets.dart';

/// The budget choices on iOS: one chip per App Store tier, each showing the
/// price the store itself gives for this device. Replaces the free amount a
/// browser or Android build asks for, because the App Store sells fixed
/// products. The line under the chips says what the chosen tier adds.
class IapTierPicker extends StatelessWidget {
  const IapTierPicker({
    required this.offers,
    required this.budgetMinor,
    required this.onChanged,
    this.enabled = true,
    super.key,
  });

  final List<IapOffer> offers;

  /// The chosen tier's budget, or null for none yet.
  final int? budgetMinor;
  final ValueChanged<IapOffer> onChanged;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final type = context.appType;
    final chosen = offers
        .where((o) => o.budgetMinor == budgetMinor)
        .firstOrNull;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Wrap(
          spacing: AppSpaceTokens.s8,
          runSpacing: AppSpaceTokens.s8,
          children: <Widget>[
            for (final o in offers)
              AppChip(
                label: o.price,
                selected: o.budgetMinor == budgetMinor,
                onPressed: enabled ? () => onChanged(o) : null,
              ),
          ],
        ),
        if (chosen != null) ...<Widget>[
          const SizedBox(height: AppSpaceTokens.s8),
          Text(
            context.l10n.adsIapBudgetLine(
              formatMoney(chosen.budgetMinor, currency: chosen.currency),
            ),
            style: type.caption.copyWith(color: colors.textSecondary),
          ),
        ],
      ],
    );
  }
}
