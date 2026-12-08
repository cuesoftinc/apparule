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
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

/// Campaign Review: what happened to a submitted ad. In Review (being
/// checked), Approved (pay it, or "scheduled to run" once paid) and Rejected
/// (the reasons and Edit Ad). A store build that may not sell promotion shows
/// a rejected ad's reason and Ask for Another Look only. Loading and Error
/// draw the same layout.
class CampaignReviewScreen extends ConsumerWidget {
  const CampaignReviewScreen({required this.id, super.key});

  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(adsCampaignProvider(id));
    final c = state.value;
    return AppScreen(
      title: AdsText.campaignReview,
      onBack: () => context.canPop()
          ? context.pop()
          : const AdsManagerRoute().go(context),
      backLabel: AdsText.back,
      actions: c == null ? const <Widget>[] : _actions(context, ref, c),
      body: switch (state) {
        AsyncData(:final value) => _Body(
          campaign: value,
          buy: ref.capabilityOn(Capability.buyPromotion),
        ),
        AsyncError() => AppLoadFailed(
          message: 'Could not load this campaign',
          retryLabel: AdsText.retry,
          onRetry: () => ref.invalidate(adsCampaignProvider(id)),
        ),
        _ => ListView(
          physics: const NeverScrollableScrollPhysics(),
          padding: appScrollPadding(
            context,
            const EdgeInsets.fromLTRB(20, 12, 20, 24),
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
          message: 'Sent for another look. A person checks it within a day.',
          kind: ToastKind.success,
        );
      }
    } on Object catch (error) {
      if (!context.mounted) return;
      final buy = ref.read(capabilitiesProvider).value?.buyPromotion ?? false;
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
    final buy = ref.capabilityOn(Capability.buyPromotion);
    return switch (c.status) {
      CampaignStatus.approved when !c.paid && !buy => const <Widget>[],
      CampaignStatus.approved when !c.paid => <Widget>[
        Button(
          label: 'Pay $total',
          expand: true,
          onPressed: () => AdPaymentRoute(id: c.id).push<void>(context),
        ),
      ],
      CampaignStatus.rejected => <Widget>[
        if (buy)
          Button(
            label: 'Edit Ad',
            expand: true,
            onPressed: () => AdEditRoute(id: c.id).push<void>(context),
          ),
        Button(
          label: 'Ask for Another Look',
          kind: buy ? ButtonKind.secondary : ButtonKind.primary,
          expand: true,
          onPressed: () => unawaited(_appeal(context, ref, c)),
        ),
      ],
      CampaignStatus.inReview => <Widget>[
        Button(
          label: 'Back to Campaigns',
          kind: ButtonKind.secondary,
          expand: true,
          onPressed: () => const AdsManagerRoute().go(context),
        ),
      ],
      _ => <Widget>[
        Button(
          label: 'View Campaign',
          expand: true,
          onPressed: () => AdsCampaignRoute(id: c.id).pushReplacement(context),
        ),
      ],
    };
  }
}

class _Body extends StatelessWidget {
  const _Body({required this.campaign, required this.buy});

  final Campaign campaign;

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
      CampaignStatus.inReview || CampaignStatus.draft => (
        ReviewResult.inReview,
        'In Review',
        'We are checking your ad. This takes up to a day.',
      ),
      CampaignStatus.rejected when !buy => (
        ReviewResult.rejected,
        'Not approved',
        'Something in this ad breaks our rules. If you think we got it wrong, '
            'ask for another look.',
      ),
      CampaignStatus.rejected => (
        ReviewResult.rejected,
        'Needs changes',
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
    return ListView(
      padding: appScrollPadding(context, const EdgeInsets.only(bottom: 24)),
      children: <Widget>[
        CampaignHeaderRow(
          campaign: c,
          onPressed: c.paid
              ? () => AdsCampaignRoute(id: c.id).push<void>(context)
              : campaignRowTap(context, c),
        ),
        const SizedBox(height: AppSpaceTokens.s16),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: ReviewResultCard(
            result: result,
            title: title,
            body: body,
            reasons: c.rejectionReasons,
          ),
        ),
        // An approved ad nobody can pay for here has no next step to list,
        // and a rejected one cannot be fixed and sent again here.
        if (buy ||
            (c.status != CampaignStatus.rejected &&
                (c.status != CampaignStatus.approved || c.paid))) ...<Widget>[
          const SizedBox(height: AppSpaceTokens.s24),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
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
  }
}
