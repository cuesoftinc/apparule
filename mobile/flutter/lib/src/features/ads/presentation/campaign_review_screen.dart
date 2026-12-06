import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/app_screen.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/campaign_parts.dart';
import 'package:apparule/src/core/ui/info_row.dart';
import 'package:apparule/src/core/ui/scroll_inset.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/core/utils/formats.dart';
import 'package:apparule/src/core/utils/money.dart';
import 'package:apparule/src/features/ads/domain/campaign.dart';
import 'package:apparule/src/features/ads/presentation/ads_parts.dart';
import 'package:apparule/src/features/ads/presentation/ads_providers.dart';
import 'package:apparule/src/features/ads/presentation/ads_text.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

/// Campaign Review: what happened to a submitted ad. In Review (being
/// checked), Approved (pay it, or "scheduled to run" once paid) and Rejected
/// (the reasons and Edit Ad). Loading and Error draw the same layout.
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
      actions: c == null ? const <Widget>[] : _actions(context, c),
      body: switch (state) {
        AsyncData(:final value) => _Body(campaign: value),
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

  List<Widget> _actions(BuildContext context, Campaign c) {
    final total = formatMoney(
      c.budgetMinor + c.vat.amountMinor,
      currency: c.currency,
    );
    return switch (c.status) {
      CampaignStatus.approved when !c.paid => <Widget>[
        Button(
          label: 'Pay $total',
          expand: true,
          onPressed: () => AdPaymentRoute(id: c.id).push<void>(context),
        ),
      ],
      CampaignStatus.rejected => <Widget>[
        Button(
          label: 'Edit Ad',
          expand: true,
          onPressed: () => const AdsCreateRoute().push<void>(context),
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
  const _Body({required this.campaign});

  final Campaign campaign;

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
      CampaignStatus.rejected => (
        ReviewResult.rejected,
        'Needs changes',
        'Something in this ad breaks our rules. Fix it and send it again.',
      ),
      CampaignStatus.approved when !c.paid => (
        ReviewResult.approved,
        'Approved',
        'Your ad passed our check. Pay to schedule it.',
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
              : null,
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
        for (final (icon, text) in next)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: AppInfoRow(icon: icon, title: text),
          ),
      ],
    );
  }
}
