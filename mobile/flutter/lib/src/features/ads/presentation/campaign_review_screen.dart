import 'dart:async' show unawaited;

import 'package:apparule/src/core/data/api_errors.dart';
import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/adaptive/top_toast.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/app_screen.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/campaign_parts.dart';
import 'package:apparule/src/core/ui/flat_list.dart';
import 'package:apparule/src/core/ui/scroll_inset.dart';
import 'package:apparule/src/core/ui/skeleton.dart';
import 'package:apparule/src/core/ui/toast.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/core/utils/formats.dart';
import 'package:apparule/src/core/utils/money.dart';
import 'package:apparule/src/core/utils/seed_media.dart';
import 'package:apparule/src/features/ads/data/ads_repository.dart';
import 'package:apparule/src/features/ads/data/iap_store.dart';
import 'package:apparule/src/features/ads/domain/campaign.dart';
import 'package:apparule/src/features/ads/presentation/ads_parts.dart';
import 'package:apparule/src/features/ads/presentation/ads_providers.dart';
import 'package:apparule/src/features/ads/presentation/ads_text.dart';
import 'package:apparule/src/features/ads/presentation/iap_providers.dart';
import 'package:apparule/src/features/capabilities/data/capabilities.dart';
import 'package:apparule/src/features/profile/presentation/you_layout.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// Campaign Review: what happened to a submitted ad. Draft (not sent yet, and
/// Edit Ad), In Review (being checked), Approved (pay it, or "scheduled to
/// run" once paid) and Rejected (the reasons and Edit Ad). A store build that
/// may not sell promotion shows the status only: a rejected ad's reason and
/// Ask for Another Look, and no What Happens Next for an ad it cannot pay for.
/// Loading and Error draw the same layout.
class CampaignReviewScreen extends ConsumerWidget {
  const CampaignReviewScreen({required this.id, super.key});

  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(adsCampaignProvider(id));
    final c = state.value;
    return YouMediaScaffold(
      media: YouCoverImage(
        image: c == null ? null : campaignImage(c, width: ImageWidth.card),
      ),
      child: AppScreen(
        title: context.l10n.adsCampaignReview,
        onBack: () => context.canPop()
            ? context.pop()
            : const AdsManagerRoute().go(context),
        backLabel: context.l10n.screenBackLabel,
        // An iPad window: the buttons directly under the review, never
        // pinned at the window's foot with a band of ground above them.
        actionPlacement: AppActionPlacement.endOfContent,
        actions: c == null || isYouWide(context) || state is! AsyncData
            ? const <Widget>[]
            : youActions(context, _actions(context, ref, c)),
        body: Builder(
          builder: (context) => switch (state) {
            AsyncData(:final value) => _Body(
              campaign: value,
              buy: ref.capabilityAllows(Capability.buyPromotion),
              actions: isYouWide(context)
                  ? _actions(context, ref, value)
                  : const <Widget>[],
            ),
            AsyncError() => YouLoadFailed(
              message: context.l10n.copy022,
              retryLabel: context.l10n.screenRetry,
              onRetry: () => ref.invalidate(adsCampaignProvider(id)),
            ),
            _ => ListView(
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
              children: const <Widget>[
                Skeleton.bone(height: 56),
                SizedBox(height: AppSpaceTokens.s24),
                Skeleton.bone(height: 120),
                SizedBox(height: AppSpaceTokens.s24),
                Skeleton.bone(height: 20, width: 160),
              ],
            ),
          },
        ),
      ),
    );
  }

  /// Ask for Another Look: a rejection the system made goes to a person
  /// unchanged; one a person made is edited instead.
  Future<void> _appeal(BuildContext context, WidgetRef ref, Campaign c) async {
    try {
      await ref.read(adsRepositoryProvider).appeal(c.id);
      ref
        ..invalidate(adsCampaignProvider(c.id))
        ..invalidate(adsCampaignsProvider);
      if (context.mounted) {
        showTopToast(
          context,
          message: context.l10n.copy049,
          kind: ToastKind.success,
        );
      }
    } on Object catch (error) {
      if (!context.mounted) return;
      final buy = ref
          .read(capabilitiesProvider)
          .allows(Capability.buyPromotion);
      showTopToast(
        context,
        message: apiErrorCode(error) != 'campaign_not_editable'
            ? context.l10n.adsAppealFailed
            : buy
            ? context.l10n.adsAppealEditFirst
            : context.l10n.adsAppealStands,
        kind: ToastKind.error,
      );
    }
  }

  List<Widget> _actions(BuildContext context, WidgetRef ref, Campaign c) {
    // On iOS the App Store takes the payment and its price is the total.
    final apple = ref.watch(iapActiveProvider);
    final split = creditSplitFor(
      ref,
      currency: c.currency,
      budgetMinor: c.budgetMinor,
      vatRateBps: c.vat.rateBps,
      apple: apple,
    );
    final price = apple && !split.used
        ? ref.watch(iapOffersProvider).value?.forBudget(c.budgetMinor)?.price
        : null;
    final total =
        price ??
        formatMoney(
          split.used
              ? split.cash + (apple ? 0 : split.vatMinor)
              : c.budgetMinor + (apple ? 0 : c.vat.amountMinor),
          currency: c.currency,
        );
    // A store build that may not sell promotion shows the review only: no
    // Pay, and no Edit Ad (editing leads back to paying).
    final buy = ref.capabilityAllows(Capability.buyPromotion);
    // A rejected ad is edited only where the deployment checks ad creatives.
    final edit = buy && ref.capabilityAllows(Capability.adsMedia);
    return switch (c.status) {
      CampaignStatus.approved when !c.paid && !buy => const <Widget>[],
      CampaignStatus.approved when !c.paid => <Widget>[
        Button(
          label: split.covers
              ? context.l10n.adsPayWithCredit
              : context.l10n.adsPayAmount(total),
          expand: true,
          onPressed: () => AdPaymentRoute(id: c.id).push<void>(context),
        ),
      ],
      CampaignStatus.draft => <Widget>[
        if (buy)
          Button(
            label: context.l10n.copy050,
            expand: true,
            onPressed: () => AdEditRoute(id: c.id).push<void>(context),
          ),
      ],
      CampaignStatus.rejected => <Widget>[
        if (edit)
          Button(
            label: context.l10n.copy050,
            expand: true,
            onPressed: () => AdEditRoute(id: c.id).push<void>(context),
          ),
        Button(
          label: context.l10n.copy051,
          kind: edit ? ButtonKind.secondary : ButtonKind.primary,
          expand: true,
          onPressed: () => unawaited(_appeal(context, ref, c)),
        ),
      ],
      CampaignStatus.inReview => <Widget>[
        Button(
          label: context.l10n.copy052,
          kind: ButtonKind.secondary,
          expand: true,
          onPressed: () => const AdsManagerRoute().go(context),
        ),
      ],
      _ => <Widget>[
        Button(
          label: context.l10n.copy039,
          expand: true,
          onPressed: () => AdsCampaignRoute(id: c.id).pushReplacement(context),
        ),
      ],
    };
  }
}

class _Body extends StatelessWidget {
  const _Body({
    required this.campaign,
    required this.buy,
    this.actions = const <Widget>[],
  });

  final Campaign campaign;

  /// The page's buttons drawn under the review (an iPad window).
  final List<Widget> actions;

  /// Whether this build may sell promotion; without it an approved ad is not
  /// told to pay.
  final bool buy;

  @override
  Widget build(BuildContext context) {
    final c = campaign;
    final colors = context.appColors;
    final type = context.appType;
    final start = c.startsAt?.toLocal();
    final (ReviewResult result, String title, String body) = switch (c.status) {
      CampaignStatus.draft => (
        ReviewResult.inReview,
        context.l10n.adsStatusDraft,
        buy
            ? context.l10n.adsReviewDraftEdit
            : context.l10n.adsReviewDraftStore,
      ),
      CampaignStatus.inReview => (
        ReviewResult.inReview,
        context.l10n.adsStatusInReview,
        context.l10n.adsReviewChecking,
      ),
      CampaignStatus.rejected when !buy => (
        ReviewResult.rejected,
        context.l10n.adsReviewNotApproved,
        context.l10n.adsReviewRejectedStore,
      ),
      CampaignStatus.rejected => (
        ReviewResult.rejected,
        context.l10n.adsReviewNeedsChanges,
        context.l10n.adsReviewRejectedFix,
      ),
      CampaignStatus.approved when !c.paid => (
        ReviewResult.approved,
        context.l10n.adsStatusApproved,
        buy
            ? context.l10n.adsReviewApprovedPay
            : context.l10n.adsReviewApprovedStore,
      ),
      _ => (
        ReviewResult.approved,
        context.l10n.adsStatusApproved,
        context.l10n.adsReviewApprovedScheduled,
      ),
    };
    final next = <(IconData, String)>[
      if (c.status == CampaignStatus.rejected) ...<(IconData, String)>[
        (AppIcons.edit, context.l10n.adsFixPicture),
        (AppIcons.eye, context.l10n.adsFixLogos),
        (AppIcons.messages, context.l10n.adsFixResend),
      ] else ...<(IconData, String)>[
        (
          AppIcons.calendar,
          start == null
              ? context.l10n.adsNextStartDate
              : context.l10n.adsNextGoesLive(
                  formatDayMonth(start),
                  formatClock(start),
                ),
        ),
        (AppIcons.megaphone, context.l10n.adsNextSponsored),
        (AppIcons.chart, context.l10n.adsNextResults),
      ],
    ];
    final list = ListView(
      shrinkWrap: actions.isNotEmpty,
      padding: appScrollPadding(
        context,
        const EdgeInsets.only(bottom: AppSpaceTokens.s24),
      ),
      children: <Widget>[
        CampaignHeaderRow(
          campaign: c,
          onPressed: campaignAtReview(c)
              ? campaignRowTap(context, c)
              : () => AdsCampaignRoute(id: c.id).push<void>(context),
        ),
        const SizedBox(height: AppSpaceTokens.s16),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpaceTokens.s20),
          child: ReviewResultCard(
            result: result,
            title: title,
            body: body,
            reasons: <String>[
              for (final r in c.rejectionReasons)
                rejectionReasonText(context.l10n, r),
            ],
          ),
        ),
        // A draft has not been sent, so nothing happens next. In a store
        // build an ad still at review cannot be paid for or sent again here,
        // so it neither goes live nor gets fixed from this build.
        if (c.status != CampaignStatus.draft &&
            (buy || !campaignAtReview(c))) ...<Widget>[
          const SizedBox(height: AppSpaceTokens.s24),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpaceTokens.s16),
            child: Text(
              c.status == CampaignStatus.rejected
                  ? context.l10n.adsHowToFix
                  : context.l10n.adsWhatNext,
              style: type.label.copyWith(color: colors.textPrimary),
            ),
          ),
          const SizedBox(height: AppSpaceTokens.s8),
          for (final (icon, text) in next)
            AppFlatRow(
              icon: icon,
              title: text,
              chevron: false,
              divider: true,
              inset: AppSpaceTokens.s16,
            ),
        ],
        const AppScreenTail(),
      ],
    );
    if (actions.isEmpty) return list;
    return youActionsUnder(list: list, buttons: actions);
  }
}
