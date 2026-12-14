import 'package:apparule/src/core/async/run_action.dart';
import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/app_screen.dart';
import 'package:apparule/src/core/ui/banner.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/flat_list.dart';
import 'package:apparule/src/core/ui/scroll_inset.dart';
import 'package:apparule/src/core/utils/money.dart';
import 'package:apparule/src/core/utils/seed_media.dart';
import 'package:apparule/src/features/ads/data/ads_repository.dart';
import 'package:apparule/src/features/ads/domain/campaign.dart';
import 'package:apparule/src/features/ads/presentation/ads_parts.dart';
import 'package:apparule/src/features/ads/presentation/ads_providers.dart';
import 'package:apparule/src/features/profile/presentation/you_layout.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// End Campaign: what ending does (the ad stops at once, the unspent budget
/// is refunded within one business day, the results stay) and the one way
/// out of it each way. Loading and Error draw the same layout.
class AdEndScreen extends ConsumerStatefulWidget {
  const AdEndScreen({required this.id, super.key});

  final String id;

  @override
  ConsumerState<AdEndScreen> createState() => _AdEndScreenState();
}

class _AdEndScreenState extends ConsumerState<AdEndScreen> {
  bool _ending = false;

  Future<void> _end() async {
    setState(() => _ending = true);
    final ok = await runAction(
      context,
      () => ref.read(adsRepositoryProvider).end(widget.id),
    );
    if (!mounted) return;
    setState(() => _ending = false);
    if (!ok) return;
    ref
      ..invalidate(adsCampaignProvider(widget.id))
      ..invalidate(adsCampaignsProvider);
    AdsCampaignRoute(id: widget.id).pushReplacement(context);
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(adsCampaignProvider(widget.id));
    final c = state.value;
    final buttons = <Widget>[
      Button(
        label: context.l10n.adsEndCampaign,
        kind: ButtonKind.destructive,
        expand: true,
        loading: _ending,
        onPressed: c == null || _ending ? null : _end,
      ),
      Button(
        label: context.l10n.copy021,
        kind: ButtonKind.secondary,
        expand: true,
        onPressed: () => context.canPop()
            ? context.pop()
            : AdsCampaignRoute(id: widget.id).go(context),
      ),
    ];
    // An iPad window: the buttons directly under the page, never pinned at
    // the window's foot with a band of ground above them.
    final inline = isYouWide(context);
    return YouMediaScaffold(
      media: YouCoverImage(
        image: c == null ? null : campaignImage(c, width: ImageWidth.card),
      ),
      child: AppScreen(
        title: context.l10n.adsEndCampaign,
        onBack: () => context.canPop()
            ? context.pop()
            : AdsCampaignRoute(id: widget.id).go(context),
        backLabel: context.l10n.screenBackLabel,
        actionPlacement: AppActionPlacement.endOfContent,
        actions: inline || state is AsyncError
            ? const <Widget>[]
            : youActions(context, buttons),
        body: switch (state) {
          AsyncData(:final value) => _Body(
            campaign: value,
            actions: inline ? buttons : const <Widget>[],
          ),
          AsyncError() => YouLoadFailed(
            message: context.l10n.copy022,
            retryLabel: context.l10n.screenRetry,
            onRetry: () => ref.invalidate(adsCampaignProvider(widget.id)),
          ),
          _ => _Body(actions: inline ? buttons : const <Widget>[]),
        },
      ),
    );
  }
}

class _Body extends StatelessWidget {
  const _Body({this.campaign, this.actions = const <Widget>[]});

  final Campaign? campaign;

  /// The page's buttons drawn under it (an iPad window).
  final List<Widget> actions;

  /// The unspent budget and, with it, the VAT paid on that part (C67). What an
  /// App Store purchase or credit paid for is not refunded; it comes back as
  /// promotion credit.
  String? _refund(Campaign c) {
    final remaining = c.remainingMinor;
    if (remaining <= 0 || c.returnsAsCredit) return null;
    final vat = c.vat.charged && c.budgetMinor > 0
        ? (remaining * c.vat.amountMinor / c.budgetMinor).floor()
        : 0;
    return formatMoney(remaining + vat, currency: c.currency);
  }

  @override
  Widget build(BuildContext context) {
    final c = campaign;
    final refund = c == null ? null : _refund(c);
    final list = ListView(
      shrinkWrap: actions.isNotEmpty,
      padding: appScrollPadding(
        context,
        const EdgeInsets.only(bottom: AppSpaceTokens.s24),
      ),
      children: <Widget>[
        if (c != null)
          CampaignHeaderRow(
            campaign: c,
            onPressed: () => AdsCampaignRoute(id: c.id).push<void>(context),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpaceTokens.s16,
            AppSpaceTokens.s8,
            AppSpaceTokens.s16,
            AppSpaceTokens.s8,
          ),
          child: Text(
            context.l10n.adsIfYouEndIt,
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
        ),
        AppFlatRow(
          icon: AppIcons.eye,
          title: context.l10n.adsEndStopsNow,
          chevron: false,
          divider: true,
          inset: AppSpaceTokens.s16,
        ),
        AppFlatRow(
          icon: AppIcons.creditCard,
          title: c != null && c.returnsAsCredit && c.remainingMinor > 0
              ? context.l10n.adsEndCredit(
                  formatMoney(c.remainingMinor, currency: c.currency),
                )
              : refund == null
              ? context.l10n.adsEndNoRefund
              : context.l10n.adsEndRefund(refund),
          chevron: false,
          divider: true,
          inset: AppSpaceTokens.s16,
        ),
        AppFlatRow(
          icon: AppIcons.chart,
          title: context.l10n.adsEndResultsStay,
          chevron: false,
          divider: true,
          inset: AppSpaceTokens.s16,
        ),
        const SizedBox(height: AppSpaceTokens.s16),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpaceTokens.s20),
          child: AppBannerRow(
            icon: AppIcons.alert,
            title: context.l10n.adsEndNoRestartTitle,
            message: context.l10n.adsEndNoRestartBody,
            tone: BannerTone.warn,
          ),
        ),
        const AppScreenTail(),
      ],
    );
    if (actions.isEmpty) return list;
    return youActionsUnder(list: list, buttons: actions);
  }
}
