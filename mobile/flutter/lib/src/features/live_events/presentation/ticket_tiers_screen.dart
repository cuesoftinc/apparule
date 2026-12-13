import 'dart:async' show unawaited;

import 'package:apparule/src/core/async/run_action.dart';
import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/language_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/banner.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/money_input.dart';
import 'package:apparule/src/core/ui/scroll_inset.dart';
import 'package:apparule/src/core/ui/sheet.dart';
import 'package:apparule/src/core/ui/skeleton.dart';
import 'package:apparule/src/core/ui/skeleton_form.dart';
import 'package:apparule/src/core/ui/skeleton_parts.dart';
import 'package:apparule/src/core/ui/text_field.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/core/utils/money.dart';
import 'package:apparule/src/core/utils/price_conversion.dart';
import 'package:apparule/src/features/live_events/data/live_repository.dart';
import 'package:apparule/src/features/live_events/domain/live_event.dart';
import 'package:apparule/src/features/live_events/presentation/live_layout.dart';
import 'package:apparule/src/features/live_events/presentation/live_providers.dart';
import 'package:apparule/src/features/live_events/presentation/live_screen_kit.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// The host's ticket tiers for one event: the sales so far and a row
/// per tier (name, price, quantity, sold) that opens the tier
/// editor. A tier that has sold is read only.
class TicketTiersScreen extends ConsumerWidget {
  const TicketTiersScreen({required this.eventId, super.key});

  final String eventId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final tiers = ref.watch(ticketTiersProvider(eventId));
    return LivePage(
      title: l10n.ticketTiersTitle,
      body: switch (tiers) {
        AsyncValue(:final value?) => _TiersList(eventId: eventId, tiers: value),
        AsyncError() => LiveLoadFailed(
          title: l10n.eventsErrorTitle,
          onRetry: () => ref.invalidate(ticketTiersProvider(eventId)),
        ),
        _ => const _TiersSkeleton(),
      },
    );
  }
}

class _TiersList extends ConsumerWidget {
  const _TiersList({required this.eventId, required this.tiers});

  final String eventId;
  final List<TicketTier> tiers;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final colors = context.appColors;
    final type = context.appType;
    final sales = ref.watch(ticketSalesProvider(eventId)).value;
    final currency =
        tiers.firstOrNull?.currency ?? ref.watch(viewerCurrencyProvider);
    final grossCurrency = (sales?.currency.isEmpty ?? true)
        ? (currency ?? '')
        : sales!.currency;
    final gross = sales == null
        ? ''
        : l10n.ticketSalesGross(
            formatMoney(sales.grossMinor, currency: grossCurrency),
          );
    final salesLine = sales == null
        ? l10n.ticketSalesSold(0)
        : '${l10n.ticketSalesSold(sales.sold)} · $gross';
    return ListView(
      padding: appScrollPadding(
        context,
        const EdgeInsets.fromLTRB(
          AppSpaceTokens.s16,
          0,
          AppSpaceTokens.s16,
          AppSpaceTokens.s24,
        ),
      ),
      children: <Widget>[
        Text(
          l10n.ticketSalesTitle,
          style: type.bodyStrong.copyWith(color: colors.textPrimary),
        ),
        const SizedBox(height: AppSpaceTokens.s4),
        Text(salesLine, style: type.body.copyWith(color: colors.textSecondary)),
        const SizedBox(height: AppSpaceTokens.s16),
        if (tiers.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: AppSpaceTokens.s16),
            child: Column(
              children: <Widget>[
                Text(
                  l10n.ticketTiersEmptyTitle,
                  style: type.bodyStrong.copyWith(color: colors.textPrimary),
                ),
                const SizedBox(height: AppSpaceTokens.s4),
                Text(
                  l10n.ticketTiersEmptyBody,
                  textAlign: TextAlign.center,
                  style: type.body.copyWith(color: colors.textSecondary),
                ),
              ],
            ),
          ),
        for (final tier in tiers)
          _TierRow(
            tier: tier,
            onPressed: () => unawaited(_edit(context, ref, tier, currency)),
          ),
        const SizedBox(height: AppSpaceTokens.s16),
        LiveButtonBox(
          child: Button(
            label: l10n.ticketTierAdd,
            expand: true,
            onPressed: () => unawaited(_edit(context, ref, null, currency)),
          ),
        ),
      ],
    );
  }

  Future<void> _edit(
    BuildContext context,
    WidgetRef ref,
    TicketTier? tier,
    String? currency,
  ) async {
    final result = await Sheet.show<_TierResult>(
      context,
      title: tier == null
          ? context.l10n.ticketTierNew
          : context.l10n.ticketTierEdit,
      child: TierForm(tier: tier, currency: currency),
    );
    if (result == null || !context.mounted) return;
    final repo = ref.read(eventRepositoryProvider);
    await runAction(context, () async {
      switch (result) {
        case _Save(:final name, :final priceMinor, :final quantity):
          if (tier == null) {
            await repo.createTier(
              eventId,
              name: name,
              priceMinor: priceMinor,
              currency: currency!,
              quantity: quantity,
            );
          } else {
            await repo.updateTier(
              tier.id,
              name: name,
              priceMinor: priceMinor,
              quantity: quantity,
            );
          }
        case _Delete():
          await repo.deleteTier(tier!.id);
      }
      ref
        ..invalidate(ticketTiersProvider(eventId))
        ..invalidate(ticketSalesProvider(eventId))
        ..invalidate(eventDetailProvider(eventId));
    });
  }
}

class _TierRow extends StatelessWidget {
  const _TierRow({required this.tier, required this.onPressed});

  final TicketTier tier;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.appColors;
    final type = context.appType;
    final price = tier.isFree
        ? l10n.ticketFree
        : formatMoney(tier.priceMinor, currency: tier.currency);
    return AppTapArea(
      onPressed: onPressed,
      radius: BorderRadius.circular(context.appRadii.md),
      semanticLabel: tier.name,
      builder: (context, state) => Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpaceTokens.s12),
        child: Row(
          children: <Widget>[
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    tier.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: type.bodyStrong.copyWith(color: colors.textPrimary),
                  ),
                  Text(
                    l10n.ticketTierMeta(price, tier.sold, tier.quantity),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: type.caption.copyWith(color: colors.textSecondary),
                  ),
                ],
              ),
            ),
            Icon(
              AppIcons.chevronRight,
              size: AppIconTokens.sm,
              color: colors.textSecondary,
            ),
          ],
        ),
      ),
    );
  }
}

sealed class _TierResult {
  const _TierResult();
}

class _Save extends _TierResult {
  const _Save(this.name, this.priceMinor, this.quantity);

  final String name;
  final int priceMinor;
  final int quantity;
}

class _Delete extends _TierResult {
  const _Delete();
}

/// The tier editor sheet: name, price and how many tickets, Save Tier and
/// Delete Tier; a tier that has sold shows its fields read only.
class TierForm extends StatefulWidget {
  const TierForm({required this.tier, required this.currency, super.key});

  final TicketTier? tier;
  final String? currency;

  @override
  State<TierForm> createState() => _TierFormState();
}

class _TierFormState extends State<TierForm> {
  late final TextEditingController _name = TextEditingController(
    text: widget.tier?.name ?? '',
  );
  late final TextEditingController _price = TextEditingController(
    text: widget.tier == null
        ? ''
        : minorToInput(
            widget.tier!.priceMinor,
            currency: widget.tier!.currency,
          ),
  );
  late final TextEditingController _quantity = TextEditingController(
    text: widget.tier == null ? '' : '${widget.tier!.quantity}',
  );
  int? _priceMinor;
  bool _tried = false;

  @override
  void initState() {
    super.initState();
    _priceMinor = widget.tier?.priceMinor;
  }

  @override
  void dispose() {
    _name.dispose();
    _price.dispose();
    _quantity.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final locked = widget.tier?.hasSales ?? false;
    final currency = widget.tier?.currency ?? widget.currency;
    if (currency == null) {
      return AppBannerRow(
        tone: BannerTone.error,
        icon: AppIcons.alertCircle,
        message: l10n.ticketTierNoCurrency,
      );
    }
    final quantity = int.tryParse(_quantity.text.trim());
    final invalid =
        _name.text.trim().isEmpty || quantity == null || quantity < 1;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: AppSpaceTokens.s12,
      children: <Widget>[
        if (locked)
          AppBannerRow(icon: AppIcons.lock, message: l10n.ticketTierLocked),
        if (_tried && invalid)
          AppBannerRow(
            tone: BannerTone.error,
            icon: AppIcons.alertCircle,
            message: l10n.ticketTierInvalid,
          ),
        AppTextField(
          label: l10n.ticketTierName,
          controller: _name,
          hintText: l10n.ticketTierNameHint,
          enabled: !locked,
          maxLength: 60,
          textCapitalization: TextCapitalization.words,
          onChanged: (_) => setState(() {}),
        ),
        MoneyInput(
          controller: _price,
          currency: currency,
          label: l10n.ticketTierPrice,
          hintText: l10n.fieldHintAmount,
          enabled: !locked,
          onChanged: (minor) => _priceMinor = minor,
        ),
        AppTextField(
          label: l10n.ticketTierQuantity,
          hintText: l10n.fieldHintCount,
          controller: _quantity,
          enabled: !locked,
          keyboardType: TextInputType.number,
          inputFormatters: <TextInputFormatter>[
            FilteringTextInputFormatter.digitsOnly,
          ],
          onChanged: (_) => setState(() {}),
        ),
        if (!locked)
          Button(
            label: l10n.ticketTierSave,
            expand: true,
            onPressed: () {
              final name = _name.text.trim();
              final count = int.tryParse(_quantity.text.trim());
              setState(() => _tried = true);
              if (name.isEmpty || count == null || count < 1) return;
              Navigator.of(context).pop(_Save(name, _priceMinor ?? 0, count));
            },
          ),
        if (widget.tier != null && !locked)
          Button(
            label: l10n.ticketTierDelete,
            kind: ButtonKind.quietDanger,
            expand: true,
            onPressed: () => Navigator.of(context).pop(const _Delete()),
          ),
      ],
    );
  }
}

/// The tiers page while it loads, in the loaded page's layout: the sales
/// title and line, three tier rows and the Add Tier button.
class _TiersSkeleton extends StatelessWidget {
  const _TiersSkeleton();

  @override
  Widget build(BuildContext context) {
    final type = context.appType;
    return ListView(
      physics: const NeverScrollableScrollPhysics(),
      padding: appScrollPadding(
        context,
        const EdgeInsets.fromLTRB(
          AppSpaceTokens.s16,
          0,
          AppSpaceTokens.s16,
          AppSpaceTokens.s24,
        ),
      ),
      children: <Widget>[
        SkeletonTextBar(style: type.bodyStrong, width: 96),
        const SizedBox(height: AppSpaceTokens.s4),
        SkeletonTextBar(style: type.body, width: 180),
        const SizedBox(height: AppSpaceTokens.s16),
        for (var i = 0; i < 3; i++)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: AppSpaceTokens.s12),
            child: Row(
              children: <Widget>[
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      SkeletonTextBar(style: type.bodyStrong),
                      SkeletonTextBar(style: type.caption, width: 200),
                    ],
                  ),
                ),
                const Skeleton.block(
                  width: AppIconTokens.sm,
                  height: AppIconTokens.sm,
                  radius: 4,
                ),
              ],
            ),
          ),
        const SizedBox(height: AppSpaceTokens.s16),
        const LiveButtonBox(child: SkeletonButton()),
      ],
    );
  }
}
