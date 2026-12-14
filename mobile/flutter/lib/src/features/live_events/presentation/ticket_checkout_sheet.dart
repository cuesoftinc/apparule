import 'dart:async' show unawaited;

import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/banner.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/choice_row.dart';
import 'package:apparule/src/core/ui/flat_list.dart';
import 'package:apparule/src/core/ui/icon_button.dart';
import 'package:apparule/src/core/ui/sheet.dart';
import 'package:apparule/src/core/ui/skeleton.dart';
import 'package:apparule/src/core/ui/skeleton_form.dart';
import 'package:apparule/src/core/ui/skeleton_text.dart';
import 'package:apparule/src/core/ui/state_message.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/core/utils/money.dart';
import 'package:apparule/src/features/capabilities/data/capabilities.dart';
import 'package:apparule/src/features/live_events/data/live_repository.dart';
import 'package:apparule/src/features/live_events/domain/live_event.dart';
import 'package:apparule/src/features/live_events/presentation/live_providers.dart';
import 'package:apparule/src/features/live_events/presentation/live_screen_kit.dart';
import 'package:apparule/src/features/live_events/presentation/ticket_checkout.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// The most tickets one purchase takes.
const int maxTicketsPerOrder = 6;

/// The buyer's sheet on an event: pick a tier and a quantity, see the total,
/// then pay on the provider's page (a free tier is
/// confirmed at once). Opens My Tickets from the done state. On iOS the paid
/// tiers of an online event, or of one whose stream is ticket-only, are not
/// listed ([sellsEventTicket]).
Future<void> showTicketCheckoutSheet(
  BuildContext context,
  Event event, {
  Future<bool> Function(Uri url)? open,
}) async {
  final view = await Sheet.show<bool>(
    context,
    title: context.l10n.ticketGet,
    child: TicketCheckoutBody(event: event, open: open),
  );
  if (view == true && context.mounted) {
    unawaited(const TicketsRoute().push<void>(context));
  }
}

enum _Phase { choose, paying, paid, failed }

/// The sheet's content; public so a test can pump it on its own.
class TicketCheckoutBody extends ConsumerStatefulWidget {
  const TicketCheckoutBody({required this.event, this.open, super.key});

  final Event event;
  final Future<bool> Function(Uri url)? open;

  @override
  ConsumerState<TicketCheckoutBody> createState() => _TicketCheckoutBodyState();
}

class _TicketCheckoutBodyState extends ConsumerState<TicketCheckoutBody> {
  String? _tierId;
  int _quantity = 1;
  _Phase _phase = _Phase.choose;
  String? _problem;
  List<Ticket> _tickets = const <Ticket>[];

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final tiers = ref.watch(ticketTiersProvider(widget.event.id));
    return switch (tiers) {
      AsyncValue(:final value?) => _body(context, value),
      AsyncError() => LiveLoadFailed(
        title: l10n.eventErrorTitle,
        onRetry: () => ref.invalidate(ticketTiersProvider(widget.event.id)),
      ),
      _ => const _TiersSkeleton(),
    };
  }

  /// Whether this app offers [tier] ([sellsEventTicket]): on iOS not a paid
  /// tier of an online event or of one whose stream is ticket-only.
  bool _sells(TicketTier tier) => sellsEventTicket(
    online: widget.event.online,
    priceMinor: tier.priceMinor,
    ticketOnlyStream: widget.event.ticketOnlyStream,
  );

  Widget _body(BuildContext context, List<TicketTier> all) {
    final l10n = context.l10n;
    final colors = context.appColors;
    final type = context.appType;
    final tiers = <TicketTier>[
      for (final t in all)
        if (_sells(t)) t,
    ];
    if (tiers.isEmpty && all.isNotEmpty && _phase == _Phase.choose) {
      return StateMessage(
        kind: StateMessageKind.empty,
        icon: AppIcons.ticket,
        title: l10n.ticketTitle,
        body: l10n.ticketNotSoldInApp,
      );
    }
    final open = <TicketTier>[
      for (final t in tiers)
        if (!t.soldOut) t,
    ];
    final tier =
        tiers.where((t) => t.id == _tierId).firstOrNull ?? open.firstOrNull;
    if (_phase == _Phase.paying) {
      return StateMessage(
        kind: StateMessageKind.empty,
        icon: AppIcons.clock,
        title: l10n.ticketWaiting,
        body: l10n.ticketWaitingBody,
      );
    }
    if (_phase == _Phase.paid) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: AppSpaceTokens.s12,
        children: <Widget>[
          StateMessage(
            kind: StateMessageKind.empty,
            icon: AppIcons.check,
            title: l10n.ticketPaidTitle,
            body: l10n.ticketPaidBody,
          ),
          for (final t in _tickets)
            Text(
              l10n.ticketCode(t.code),
              textAlign: TextAlign.center,
              style: type.bodyStrong.copyWith(color: colors.textPrimary),
            ),
          Button(
            label: l10n.ticketViewMine,
            expand: true,
            onPressed: () => Navigator.of(context).pop(true),
          ),
        ],
      );
    }
    if (tier == null) {
      return StateMessage(
        kind: StateMessageKind.empty,
        icon: AppIcons.ticket,
        title: l10n.ticketSoldOutLabel,
        body: l10n.ticketSoldOutBody,
      );
    }
    final most = tier.remaining.clamp(1, maxTicketsPerOrder);
    final quantity = _quantity.clamp(1, most);
    final total = tier.priceMinor * quantity;
    final totalText = tier.isFree
        ? l10n.ticketFree
        : formatMoney(total, currency: tier.currency);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: AppSpaceTokens.s12,
      children: <Widget>[
        if (_phase == _Phase.failed || _problem != null)
          AppBannerRow(
            tone: BannerTone.error,
            icon: AppIcons.alertCircle,
            title: l10n.ticketFailedTitle,
            message: _problem ?? l10n.ticketFailedBody,
          ),
        Text(
          l10n.ticketChoose,
          style: type.bodyStrong.copyWith(color: colors.textPrimary),
        ),
        Column(
          children: <Widget>[
            for (final t in tiers)
              AppChoiceRow(
                title: t.name,
                detail: t.soldOut
                    ? l10n.ticketSoldOutLabel
                    : '${_price(l10n, t)} · ${l10n.ticketLeft(t.remaining)}',
                selected: t.id == tier.id,
                onChanged: t.soldOut
                    ? null
                    : (_) => setState(() => _tierId = t.id),
              ),
          ],
        ),
        Row(
          children: <Widget>[
            Expanded(
              child: Text(
                l10n.ticketQuantity,
                style: type.bodyStrong.copyWith(color: colors.textPrimary),
              ),
            ),
            AppIconButton(
              icon: AppIcons.minus,
              semanticLabel: l10n.ticketFewer,
              onPressed: quantity > 1
                  ? () => setState(() => _quantity = quantity - 1)
                  : null,
            ),
            SizedBox(
              width: 40,
              child: Text(
                '$quantity',
                textAlign: TextAlign.center,
                style: type.bodyStrong.copyWith(color: colors.textPrimary),
              ),
            ),
            AppIconButton(
              icon: AppIcons.plus,
              semanticLabel: l10n.ticketMore,
              onPressed: quantity < most
                  ? () => setState(() => _quantity = quantity + 1)
                  : null,
            ),
          ],
        ),
        Row(
          children: <Widget>[
            Expanded(
              child: Text(
                l10n.ticketTotal,
                style: type.body.copyWith(color: colors.textSecondary),
              ),
            ),
            Text(
              totalText,
              style: type.bodyStrong.copyWith(color: colors.textPrimary),
            ),
          ],
        ),
        Button(
          label: tier.isFree
              ? l10n.ticketConfirmFree
              : l10n.ticketPay(totalText),
          expand: true,
          onPressed: () => unawaited(_pay(tier, quantity)),
        ),
      ],
    );
  }

  static String _price(AppLocalizations l10n, TicketTier t) => t.isFree
      ? l10n.ticketFree
      : formatMoney(t.priceMinor, currency: t.currency);

  Future<void> _pay(TicketTier tier, int quantity) async {
    // The one step that opens the provider's page: never for a tier this app
    // does not sell, whatever led here.
    if (!_sells(tier)) return;
    final repo = ref.read(eventRepositoryProvider);
    setState(() {
      _phase = _Phase.paying;
      _problem = null;
    });
    try {
      final checkout = await repo.checkout(
        widget.event.id,
        tierId: tier.id,
        quantity: quantity,
      );
      final TicketVerification? verified;
      if (!checkout.settled) {
        verified = await runTicketCheckout(repo, checkout, open: widget.open);
      } else if (checkout.tickets.isNotEmpty) {
        verified = TicketVerification(
          order: checkout.order,
          tickets: checkout.tickets,
        );
      } else {
        verified = await repo.verifyPayment(
          checkout.order.id,
          reference: checkout.order.reference,
        );
      }
      if (!mounted) return;
      ref
        ..invalidate(ticketTiersProvider(widget.event.id))
        ..invalidate(myTicketsProvider);
      setState(() {
        _tickets = verified?.tickets ?? const <Ticket>[];
        _phase = verified == null ? _Phase.failed : _Phase.paid;
      });
    } on Object {
      if (!mounted) return;
      setState(() {
        _phase = _Phase.failed;
        _problem = context.l10n.actionFailedToast;
      });
    }
  }
}

/// The sheet while its tiers load, in the loaded sheet's layout: Choose, two
/// tier rows, the quantity row, the total line and the pay button.
class _TiersSkeleton extends StatelessWidget {
  const _TiersSkeleton();

  @override
  Widget build(BuildContext context) {
    final type = context.appType;
    return ExcludeSemantics(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: AppSpaceTokens.s12,
        children: <Widget>[
          SkeletonText(style: type.bodyStrong, width: 80),
          const Column(
            children: <Widget>[
              AppFlatRowSkeleton(icon: false),
              AppFlatRowSkeleton(icon: false),
            ],
          ),
          SizedBox(
            height: AppIconButton.touchTarget,
            child: Row(
              children: <Widget>[
                SkeletonText(style: type.bodyStrong, width: 80),
                const Spacer(),
                const Skeleton.block(width: 124, height: 32, radius: 16),
              ],
            ),
          ),
          Row(
            children: <Widget>[
              SkeletonText(style: type.body, width: 48),
              const Spacer(),
              SkeletonText(style: type.bodyStrong, width: 64),
            ],
          ),
          const SkeletonButton(),
        ],
      ),
    );
  }
}
