import 'package:apparule/src/core/l10n/l10n.dart';
import 'dart:async' show unawaited;

import 'package:apparule/src/core/data/api_errors.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/adaptive/top_toast.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/app_screen.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/campaign_parts.dart';
import 'package:apparule/src/core/ui/scroll_inset.dart';
import 'package:apparule/src/core/ui/toast.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/core/utils/formats.dart';
import 'package:apparule/src/core/utils/money.dart';
import 'package:apparule/src/features/ads/data/ads_repository.dart';
import 'package:apparule/src/features/ads/domain/campaign.dart';
import 'package:apparule/src/features/ads/presentation/ads_parts.dart';
import 'package:apparule/src/features/ads/presentation/ads_providers.dart';
import 'package:apparule/src/features/ads/presentation/ads_text.dart';
import 'package:apparule/src/features/capabilities/data/capabilities.dart';
import 'package:apparule/src/features/profile/presentation/you_layout.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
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
      media: YouCoverImage(image: c == null ? null : campaignImage(c)),
      child: AppScreen(
        title: AdsText.campaignReview,
        onBack: () => context.canPop()
            ? context.pop()
            : const AdsManagerRoute().go(context),
        backLabel: AdsText.back,
        // An iPad window: the buttons directly under the review, never
        // pinned at the window's foot with a band of ground above them.
        actions: c == null || isYouWide(context)
            ? const <Widget>[]
            : youActions(context, _actions(context, ref, c)),
        body: switch (state) {
          AsyncData(:final value) => _Body(
            campaign: value,
            buy: ref.capabilityAllows(Capability.buyPromotion),
            actions: isYouWide(context)
                ? _actions(context, ref, value)
                : const <Widget>[],
          ),
          AsyncError() => YouLoadFailed(
            message: context.l10n.copy022,
            retryLabel: AdsText.retry,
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
              AppBone(height: 56),
              SizedBox(height: AppSpaceTokens.s24),
              AppBone(height: 120),
              SizedBox(height: AppSpaceTokens.s24),
              AppBone(height: 20, width: 160),
            ],
          ),
        },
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
            ? 'We could not send this ad for another look. Try again.'
            : buy
            ? 'A person already looked at this ad. Edit it and send it again.'
            : 'A person already looked at this ad, so its answer stands.',
        kind: ToastKind.error,
      );
    }
  }

  List<Widget> _actions(BuildContext context, WidgetRef ref, Campaign c) {
    final total = formatMoney(
      c.budgetMinor + c.vat.amountMinor,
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
          label: 'Pay $total',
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
        'Draft',
        buy
            ? 'This ad has not been sent for review. Edit it to send it.'
            : 'This ad has not been sent for review.',
      ),
      CampaignStatus.inReview => (
        ReviewResult.inReview,
        'In Review',
        'We are checking your ad. This takes up to a day.',
      ),
      CampaignStatus.rejected when !buy => (
        ReviewResult.rejected,
        'Not Approved',
        'Something in this ad breaks our rules. If you think we got it wrong, '
            'ask for another look.',
      ),
      CampaignStatus.rejected => (
        ReviewResult.rejected,
        'Needs Changes',
        'Something in this ad breaks our rules. Fix it and send it again.',
      ),
      CampaignStatus.approved when !c.paid => (
        ReviewResult.approved,
        'Approved',
        buy
            ? 'Your ad passed our check. Pay to schedule it.'
            : 'Your ad passed our check.',
      ),
      _ => (
        ReviewResult.approved,
        'Approved',
        'Your ad passed our check and is scheduled to run.',
      ),
    };
    final next = <(IconData, String)>[
      if (c.status == CampaignStatus.rejected) ...<(IconData, String)>[
        (LucideIcons.pencil, 'Use a picture of your own work'),
        (AppIcons.eye, 'Remove logos you do not own'),
        (LucideIcons.send, 'Send the ad again for review'),
      ] else ...<(IconData, String)>[
        (
          AppIcons.calendar,
          start == null
              ? 'Your ad goes live on its start date'
              : 'Your ad goes live on ${formatDayMonth(start)} '
                    'at ${formatClock(start)}',
        ),
        (AppIcons.megaphone, 'People see it labelled Sponsored'),
        (LucideIcons.chartColumn, 'Results appear here every day'),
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
            reasons: c.rejectionReasons,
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
                  ? 'How to Fix It'
                  : 'What Happens Next',
              style: type.label.copyWith(color: colors.textPrimary),
            ),
          ),
          const SizedBox(height: AppSpaceTokens.s8),
          for (final (icon, text) in next) AdListRow(icon: icon, text: text),
        ],
      ],
    );
    if (actions.isEmpty) return list;
    return youActionsUnder(list: list, buttons: actions);
  }
}
