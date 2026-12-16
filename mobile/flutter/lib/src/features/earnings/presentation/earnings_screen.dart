import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/app_screen.dart';
import 'package:apparule/src/core/ui/app_surface.dart';
import 'package:apparule/src/core/ui/badge.dart';
import 'package:apparule/src/core/ui/banner.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/earnings_summary.dart';
import 'package:apparule/src/core/ui/empty_state.dart';
import 'package:apparule/src/core/ui/flat_list.dart';
import 'package:apparule/src/core/ui/icon_button.dart';
import 'package:apparule/src/core/ui/info_row.dart';
import 'package:apparule/src/core/ui/scroll_inset.dart';
import 'package:apparule/src/core/ui/sheet.dart';
import 'package:apparule/src/core/ui/skeleton.dart';
import 'package:apparule/src/core/ui/transaction_row.dart';
import 'package:apparule/src/core/utils/clock.dart';
import 'package:apparule/src/core/utils/formats.dart';
import 'package:apparule/src/core/utils/money.dart';
import 'package:apparule/src/core/utils/price_conversion.dart';
import 'package:apparule/src/features/earnings/data/earnings_repository.dart';
import 'package:apparule/src/features/earnings/domain/earnings.dart';
import 'package:apparule/src/features/earnings/domain/payout.dart';
import 'package:apparule/src/features/earnings/presentation/earnings_view_model.dart';
import 'package:apparule/src/features/earnings/presentation/payout_account_view_model.dart';
import 'package:apparule/src/features/profile/presentation/you_layout.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// Earnings and payouts: the balance explainer as the header subtitle, the
/// Available and In Escrow cards, the payout-account status surface (kind
/// badge and Change, or Add), and the Recent Activity ledger with tabular
/// figures. States: non-designer empty (becomes the designer onboarding),
/// loading skeleton in the loaded layout, error with retry, KYC-lapse
/// banner, empty ledger and populated. The ellipsis button requests an early
/// payout; the repository moves the balance into a processing row.
class EarningsScreen extends ConsumerWidget {
  const EarningsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final state = ref.watch(earningsViewModelProvider);
    final status = ref.watch(designerStatusProvider).value;

    Future<void> requestPayout() async {
      final confirmed = await Sheet.show<bool>(
        context,
        title: l10n.earningsRequestPayoutTitle,
        child: const _RequestPayoutConfirm(),
      );
      if (confirmed ?? false) {
        await ref.read(earningsViewModelProvider.notifier).requestPayout();
      }
    }

    return YouInset(
      child: AppScreen(
        heading: l10n.earningsTitle,
        subtitle: switch (state) {
          AsyncData(value: != null) || AsyncLoading() => l10n.earningsExplainer,
          _ => null,
        },
        onBack: () {
          if (context.canPop()) {
            context.pop();
          } else {
            const ProfileRoute().go(context);
          }
        },
        backLabel: l10n.screenBackLabel,
        headerAction: switch (state) {
          AsyncData(:final value?)
              when value.availableCents > 0 &&
                  ref.watch(earningsRepositoryProvider).canRequestPayout =>
            AppIconButton(
              icon: AppIcons.more,
              plain: true,
              semanticLabel: l10n.earningsRequestPayoutTitle,
              onPressed: requestPayout,
            ),
          _ => null,
        },
        body: switch (state) {
          AsyncData(:final value?) => _EarningsBody(
            earnings: value,
            status: status,
          ),
          // Null is the expected non-designer case: the become-a-designer
          // empty state, never an error surface.
          AsyncData() => EmptyStateBody(
            kind: EmptyStateKind.earningsDesigner,
            onCta: () => const DesignerOnboardingRoute().push<void>(context),
          ),
          AsyncError() => YouLoadFailed(
            message: l10n.screenLoadFailed,
            retryLabel: l10n.screenRetry,
            onRetry: () => ref.invalidate(earningsViewModelProvider),
          ),
          _ => const _EarningsSkeleton(),
        },
      ),
    );
  }
}

/// The loading state in the loaded layout: two cards, the account surface,
/// the section label and three ledger rows.
class _EarningsSkeleton extends StatelessWidget {
  const _EarningsSkeleton();

  @override
  Widget build(BuildContext context) {
    return ListView(
      physics: const NeverScrollableScrollPhysics(),
      padding: appScrollPadding(
        context,
        const EdgeInsets.fromLTRB(
          AppSpaceTokens.s20,
          AppSpaceTokens.s12,
          AppSpaceTokens.s20,
          AppSpaceTokens.s24,
        ),
      ),
      children: <Widget>[
        const Row(
          spacing: AppSpaceTokens.s12,
          children: <Widget>[
            Expanded(child: _CardBone(height: 72)),
            Expanded(child: _CardBone(height: 72)),
          ],
        ),
        const SizedBox(height: AppSpaceTokens.s16),
        const _CardBone(height: 128),
        const SizedBox(height: AppSpaceTokens.s24),
        const Skeleton.block(width: 140, height: 14),
        const SizedBox(height: AppSpaceTokens.s12),
        AppSurface(
          padding: EdgeInsets.zero,
          child: Column(
            children: <Widget>[
              for (var i = 0; i < 5; i++) const _LedgerRowBone(),
            ],
          ),
        ),
      ],
    );
  }
}

class _EarningsBody extends ConsumerWidget {
  const _EarningsBody({required this.earnings, required this.status});

  final Earnings earnings;
  final DesignerStatus? status;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final account = status?.payoutAccount;
    final viaStripe =
        ref.watch(payoutBanksProvider).value?.route == PayoutRoute.stripe;
    final connect = viaStripe ? ref.watch(connectStatusProvider).value : null;
    final now = ref.watch(clockProvider)();
    // Two currencies sharing a symbol on this screen read US$ and CA$ (C60).
    // An account with no payments yet carries no currency: the viewer's own.
    final currency = earnings.currency.isNotEmpty
        ? earnings.currency
        : (ref.watch(viewerCurrencyProvider) ?? '');
    final disambiguate = currenciesClash(<String>[
      currency,
      for (final entry in earnings.transactions) entry.currency,
    ]);

    return ListView(
      padding: appScrollPadding(
        context,
        const EdgeInsets.fromLTRB(
          AppSpaceTokens.s20,
          AppSpaceTokens.s12,
          AppSpaceTokens.s20,
          AppSpaceTokens.s24,
        ),
      ),
      children: <Widget>[
        // An iPad window: the balance and the payout account beside the
        // recent activity.
        YouColumns(
          minColumn: 340,
          maxColumns: 2,
          gap: AppSpaceTokens.s40,
          children: <Widget>[
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                if (account?.kycState == KycState.lapsed) ...<Widget>[
                  AppBanner(
                    tone: BannerTone.warn,
                    message: l10n.kycLapsedBanner,
                    actionLabel: l10n.kycLapsedReverify,
                    onAction: () =>
                        const PayoutAccountRoute().push<void>(context),
                  ),
                  const SizedBox(height: AppSpaceTokens.s12),
                ],
                EarningsSummary(
                  balanceCents: earnings.availableCents,
                  pendingCents: earnings.pendingCents,
                  currency: currency,
                  disambiguate: disambiguate,
                ),
                if (earnings.frozenCents > 0) ...<Widget>[
                  const SizedBox(height: AppSpaceTokens.s8),
                  Text(
                    l10n.earningsFrozenNote(
                      formatMoney(
                        earnings.frozenCents,
                        currency: currency,
                        disambiguate: disambiguate,
                      ),
                    ),
                    key: const ValueKey<String>('earnings-frozen-note'),
                    style: Theme.of(context)
                        .extension<AppTypography>()!
                        .caption
                        .copyWith(
                          color: Theme.of(
                            context,
                          ).extension<AppColors>()!.textSecondary,
                        ),
                  ),
                ],
                const SizedBox(height: AppSpaceTokens.s16),
                if (viaStripe)
                  _ConnectSurface(status: connect)
                else if (account != null)
                  AppSurface(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      spacing: AppSpaceTokens.s12,
                      children: <Widget>[
                        AppInfoRow(
                          icon: AppIcons.bank,
                          title:
                              '${account.bankName} ••• ${account.accountLast4}',
                          detail: account.accountName,
                        ),
                        Row(
                          children: <Widget>[
                            AppBadge(
                              label: switch (account.kycState) {
                                KycState.verified => l10n.payoutStateVerified,
                                KycState.lapsed => l10n.payoutStateLapsed,
                                KycState.pending => l10n.payoutStatePending,
                              },
                              kind: account.kycState == KycState.verified
                                  ? AppBadgeKind.fitsYou
                                  : AppBadgeKind.tight,
                            ),
                            const Spacer(),
                            AppIconButton(
                              icon: AppIcons.edit,
                              semanticLabel: l10n.earningsChangeAccount,
                              size: AppIconButtonSize.s,
                              onPressed: () => const PayoutAccountRoute()
                                  .push<void>(context),
                            ),
                          ],
                        ),
                      ],
                    ),
                  )
                else if (!(status?.payoutsAvailable ?? true))
                  AppSurface(
                    child: AppInfoRow(
                      icon: AppIcons.bank,
                      title: l10n.payoutTitle,
                      detail: l10n.earningsPayoutsUnavailable,
                    ),
                  )
                else
                  AppSurface(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      spacing: AppSpaceTokens.s12,
                      children: <Widget>[
                        AppInfoRow(
                          icon: AppIcons.bank,
                          title: l10n.payoutTitle,
                          detail: l10n.earningsNoAccount,
                        ),
                        Align(
                          alignment: AlignmentDirectional.centerEnd,
                          child: Button(
                            label: l10n.earningsAddAccount,
                            kind: ButtonKind.ghost,
                            size: ButtonSize.sm,
                            onPressed: () =>
                                const PayoutAccountRoute().push<void>(context),
                          ),
                        ),
                      ],
                    ),
                  ),
                const SizedBox(height: AppSpaceTokens.s24),
              ],
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                AppSectionHead(l10n.earningsRecentActivity, inset: 0),
                const SizedBox(height: AppSpaceTokens.s12),
                if (earnings.transactions.isEmpty)
                  EmptyState(
                    kind: (status?.payoutsAvailable ?? true)
                        ? EmptyStateKind.earningsLedger
                        : EmptyStateKind.earningsLedgerUnpaid,
                  )
                else
                  AppSurface(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpaceTokens.s16,
                    ),
                    child: Column(
                      children: <Widget>[
                        for (final (index, entry)
                            in earnings.transactions.indexed)
                          TransactionRow(
                            kind: switch (entry.kind) {
                              EarningsEntryKind.payout =>
                                TransactionKind.payout,
                              EarningsEntryKind.escrowHeld =>
                                TransactionKind.escrowHeld,
                              EarningsEntryKind.escrowFrozen =>
                                TransactionKind.escrowFrozen,
                              EarningsEntryKind.refund =>
                                TransactionKind.refund,
                              EarningsEntryKind.feeLine =>
                                TransactionKind.feeLine,
                            },
                            amountCents: entry.amountCents,
                            currency: entry.currency,
                            disambiguate: disambiguate,
                            label: entry.label,
                            orderNumber: entry.orderNumber,
                            providerRef: entry.providerRef,
                            dateLabel: entry.sent
                                ? l10n.earningsSentNextWorkingDay
                                : entry.failed
                                ? l10n.earningsPayoutFailed
                                : (entry.kind == EarningsEntryKind.payout &&
                                          entry.held) ||
                                      now.difference(entry.createdAt).inDays < 1
                                ? l10n.earningsProcessing
                                : formatMonthDay(entry.createdAt),
                            showDivider:
                                index < earnings.transactions.length - 1,
                          ),
                      ],
                    ),
                  ),
              ],
            ),
          ],
        ),
      ],
    );
  }
}

/// The payout-request confirm: quiet framing with no danger chrome, since
/// it moves money to the bank and destroys nothing.
class _RequestPayoutConfirm extends ConsumerWidget {
  const _RequestPayoutConfirm();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final typography = theme.extension<AppTypography>()!;
    final earnings = ref.watch(earningsViewModelProvider).value;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        if (earnings != null)
          Text(
            l10n.earningsRequestPayoutBody(
              formatMoney(earnings.availableCents, currency: earnings.currency),
            ),
            style: typography.body.copyWith(color: colors.textSecondary),
          ),
        const SizedBox(height: AppSpaceTokens.s16),
        Button(
          label: l10n.earningsRequestPayoutConfirm,
          expand: true,
          onPressed: () => Navigator.of(context).pop(true),
        ),
        const SizedBox(height: AppSpaceTokens.s8),
        Button(
          label: l10n.earningsRequestPayoutCancel,
          kind: ButtonKind.secondary,
          expand: true,
          onPressed: () => Navigator.of(context).pop(false),
        ),
      ],
    );
  }
}

/// The payout-account surface of a designer paid through Stripe Connect: the
/// status Stripe last reported and the way to Stripe's onboarding. While the
/// status loads it keeps its shape.
class _ConnectSurface extends StatelessWidget {
  const _ConnectSurface({required this.status});

  final ConnectStatus? status;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final state = status?.state;
    final (label, action) = switch (state) {
      null => ('', null),
      ConnectState.none => (l10n.connectStateNone, l10n.connectActionSetUp),
      ConnectState.pending => (
        l10n.connectStatePending,
        l10n.connectActionContinue,
      ),
      ConnectState.needsInfo => (
        l10n.connectStateNeedsInfo,
        l10n.connectActionUpdate,
      ),
      ConnectState.active => (l10n.connectStateActive, null),
    };
    return AppSurface(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: AppSpaceTokens.s12,
        children: <Widget>[
          AppInfoRow(
            icon: AppIcons.bank,
            title: l10n.payoutTitle,
            detail: switch (state) {
              null => ' ',
              ConnectState.none => l10n.connectLineNone,
              ConnectState.pending => l10n.connectLinePending,
              ConnectState.needsInfo => l10n.connectLineNeedsInfo,
              ConnectState.active => l10n.connectLineActive,
            },
          ),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: <Widget>[
              if (state != null)
                AppBadge(
                  label: label,
                  kind: state == ConnectState.active
                      ? AppBadgeKind.fitsYou
                      : AppBadgeKind.tight,
                ),
              if (action != null)
                Button(
                  label: action,
                  kind: ButtonKind.ghost,
                  size: ButtonSize.sm,
                  onPressed: () =>
                      const PayoutAccountRoute().push<void>(context),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _CardBone extends StatelessWidget {
  const _CardBone({required this.height});

  final double height;

  @override
  Widget build(BuildContext context) => Skeleton.block(
    width: double.infinity,
    height: height,
    radius: Theme.of(context).extension<AppRadii>()!.lg,
  );
}

/// One earnings ledger row (64 px: a 36 disc, two lines, the amount).
class _LedgerRowBone extends StatelessWidget {
  const _LedgerRowBone();

  @override
  Widget build(BuildContext context) => const SizedBox(
    height: 64,
    child: Padding(
      padding: EdgeInsets.symmetric(horizontal: AppSpaceTokens.s16),
      child: Row(
        spacing: AppSpaceTokens.s12,
        children: <Widget>[
          Skeleton.block(width: 36, height: 36, round: true),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: AppSpaceTokens.s8,
              children: <Widget>[
                Skeleton.block(width: 140, height: 14),
                Skeleton.block(width: 100, height: 12),
              ],
            ),
          ),
          Skeleton.block(width: 64, height: 14),
        ],
      ),
    ),
  );
}
