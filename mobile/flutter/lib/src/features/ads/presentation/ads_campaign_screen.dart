import 'package:apparule/src/core/async/run_action.dart';
import 'package:apparule/src/core/data/api_errors.dart';
import 'package:apparule/src/core/data/not_found.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/app_screen.dart';
import 'package:apparule/src/core/ui/banner.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/campaign_parts.dart';
import 'package:apparule/src/core/ui/empty_state.dart';
import 'package:apparule/src/core/ui/error_state.dart';
import 'package:apparule/src/core/ui/header.dart';
import 'package:apparule/src/core/ui/info_row.dart';
import 'package:apparule/src/core/ui/scroll_inset.dart';
import 'package:apparule/src/core/ui/stat.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/core/utils/formats.dart';
import 'package:apparule/src/core/utils/money.dart';
import 'package:apparule/src/features/ads/data/ads_repository.dart';
import 'package:apparule/src/features/ads/domain/ads_models.dart';
import 'package:apparule/src/features/ads/domain/campaign.dart';
import 'package:apparule/src/features/ads/presentation/ads_parts.dart';
import 'package:apparule/src/features/ads/presentation/ads_providers.dart';
import 'package:apparule/src/features/ads/presentation/ads_text.dart';
import 'package:apparule/src/features/ads/presentation/campaign_review_screen.dart';
import 'package:apparule/src/features/capabilities/data/capabilities.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:dio/dio.dart' show DioException;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// Campaign Detail: the campaign row, the spend bar, reached, clicks and
/// impressions, reach per day, the placement, and the actions for its status
/// (Add Budget and Pause, Resume, or nothing once ended or in a store build
/// that may not sell promotion). States: Loading,
/// Error, Offline, No Access, Empty (nothing has run yet), Paused, Budget
/// Used and Ended. A campaign still at review ([campaignAtReview]: a draft,
/// in review, rejected, or approved and not paid) shows Campaign Review
/// instead, so a notification or link that names it lands on its review.
class AdsCampaignScreen extends ConsumerWidget {
  const AdsCampaignScreen({required this.id, super.key});

  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(adsCampaignProvider(id));
    final campaign = state.value;
    if (campaign != null && campaignAtReview(campaign)) {
      return CampaignReviewScreen(id: id);
    }
    // A store build that may not sell promotion shows status and results
    // only: no End, Pause, Resume or Add Budget.
    final buy = ref.capabilityAllows(Capability.buyPromotion);
    final live =
        buy &&
        campaign != null &&
        campaign.paid &&
        campaign.status != CampaignStatus.ended &&
        campaign.status != CampaignStatus.cancelled;
    return AppScreen(
      title: AdsText.campaignDetail,
      onBack: () => context.canPop()
          ? context.pop()
          : const AdsManagerRoute().go(context),
      backLabel: AdsText.back,
      headerAction: live
          ? AppHeaderAction(
              label: 'End',
              onPressed: () => AdEndRoute(id: id).push<void>(context),
            )
          : null,
      actions: campaign == null
          ? const <Widget>[]
          : _actions(context, ref, campaign),
      body: switch (state) {
        AsyncData(:final value) => _Body(campaign: value, buy: buy),
        AsyncError(:final error)
            when isNoAccess(error) || error is NotFoundError =>
          const EmptyStateBody(kind: EmptyStateKind.adsDesignerOnly),
        AsyncError(:final error) => ErrorState(
          kind: error is DioException && error.response == null
              ? ErrorStateKind.offline
              : ErrorStateKind.generic,
          message: AdsText.loadFailed,
          onRetry: () => ref.invalidate(adsCampaignProvider(id)),
        ),
        _ => const _Skeleton(),
      },
    );
  }

  List<Widget> _actions(BuildContext context, WidgetRef ref, Campaign c) {
    Future<void> act(Future<Object?> Function() call) async {
      final ok = await runAction(context, () async {
        await call();
      });
      if (ok) {
        ref
          ..invalidate(adsCampaignProvider(id))
          ..invalidate(adsCampaignsProvider);
      }
    }

    final ended =
        c.status == CampaignStatus.ended ||
        c.status == CampaignStatus.cancelled;
    if (ended || !c.paid) return const <Widget>[];
    if (!ref.capabilityAllows(Capability.buyPromotion)) return const <Widget>[];
    final repo = ref.read(adsRepositoryProvider);
    final addBudget = Button(
      label: AdsText.addBudget,
      kind: c.status == CampaignStatus.paused
          ? ButtonKind.secondary
          : c.status == CampaignStatus.scheduled
          ? ButtonKind.secondary
          : ButtonKind.primary,
      expand: true,
      onPressed: () => AdAddBudgetRoute(id: id).push<void>(context),
    );
    return switch (c.status) {
      CampaignStatus.paused => <Widget>[
        if (c.pausedReason == null || c.pausedReason == 'advertiser')
          Button(
            label: AdsText.resumeCampaign,
            expand: true,
            onPressed: () => act(() => repo.resume(id)),
          ),
        addBudget,
      ],
      CampaignStatus.active => <Widget>[
        addBudget,
        Button(
          label: AdsText.pauseCampaign,
          kind: ButtonKind.secondary,
          expand: true,
          onPressed: () => act(() => repo.pause(id)),
        ),
      ],
      CampaignStatus.budgetUsed => <Widget>[addBudget],
      _ => <Widget>[addBudget],
    };
  }
}

class _Skeleton extends StatelessWidget {
  const _Skeleton();

  @override
  Widget build(BuildContext context) => ListView(
    physics: const NeverScrollableScrollPhysics(),
    padding: appScrollPadding(
      context,
      const EdgeInsets.fromLTRB(20, 12, 20, 24),
    ),
    children: const <Widget>[
      AppBone(height: 56),
      SizedBox(height: AppSpaceTokens.s16),
      AppBone(height: 20),
      SizedBox(height: AppSpaceTokens.s24),
      AppBone(height: 44),
      SizedBox(height: AppSpaceTokens.s24),
      AppBone(height: 180),
    ],
  );
}

class _Body extends ConsumerWidget {
  const _Body({required this.campaign, required this.buy});

  final Campaign campaign;

  /// Whether this build may sell promotion; without it a paused ad is not
  /// told to resume, which it cannot do here.
  final bool buy;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = campaign;
    final report = ref.watch(adsReportProvider(c.id)).value;
    final colors = context.appColors;
    final type = context.appType;
    final fraction = c.spendFraction.clamp(0, 1).toDouble();
    final percent = '${(fraction * 100).round()}%';
    final days = _lastSeven(report);
    final values = <int>[for (final d in days) d.reach];
    final hasData = values.any((v) => v > 0);
    // Only an ad that runs, or one this build can resume, gets numbers later.
    final runs =
        c.status == CampaignStatus.scheduled ||
        c.status == CampaignStatus.active ||
        (buy && c.status == CampaignStatus.paused);
    var selected = values.length - 1;
    var best = -1;
    for (var i = 0; i < values.length; i++) {
      if (values[i] >= best && values[i] > 0) {
        best = values[i];
        selected = i;
      }
    }
    final day = days[selected].day;
    return ListView(
      padding: appScrollPadding(context, const EdgeInsets.only(bottom: 24)),
      children: <Widget>[
        CampaignHeaderRow(campaign: c, onPressed: campaignRowTap(context, c)),
        if (c.status == CampaignStatus.paused)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
            child: AppBannerRow(
              icon: AppIcons.alert,
              title: 'Your ad is paused',
              message: _pausedLine(c),
              tone: BannerTone.warn,
            ),
          ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: SpendBar(
            // A store build names no amount, only how much has run.
            spentLabel: buy
                ? '${formatMoney(c.spentMinor, currency: c.currency)} of '
                      '${formatMoney(c.budgetMinor, currency: c.currency)} '
                      'spent'
                : 'Budget spent',
            percentLabel: percent,
            fraction: fraction,
            state: switch (c.status) {
              CampaignStatus.paused => SpendBarState.paused,
              CampaignStatus.budgetUsed => SpendBarState.used,
              _ when fraction >= 0.9 => SpendBarState.nearLimit,
              _ => SpendBarState.active,
            },
          ),
        ),
        const SizedBox(height: AppSpaceTokens.s20),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Row(
            children: <Widget>[
              Expanded(
                child: AppStat(
                  label: 'Reached',
                  value: formatCount(report?.reach ?? 0),
                ),
              ),
              Expanded(
                child: AppStat(
                  label: 'Clicks',
                  value: formatCount(report?.clicks ?? 0),
                ),
              ),
              Expanded(
                child: c.postId == null
                    ? AppStat(
                        label: 'Impressions',
                        value: formatCount(report?.impressions ?? 0),
                      )
                    : AppStat(
                        label: 'Saves',
                        value: formatCount(report?.saves ?? 0),
                      ),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpaceTokens.s20),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: DailyChart(
            title: 'Reach per Day',
            caption: hasData
                ? '${_weekday(day)} ${formatDayMonth(day)} · '
                      '${formatCount(values[selected])} people'
                : runs
                ? 'Data appears once the ad runs'
                : 'No reach in the last seven days',
            values: values,
            labels: <String>[for (final d in days) _initial(d.day)],
            selected: hasData ? selected : -1,
          ),
        ),
        if (!hasData && runs)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
            child: Text(
              'No reach yet. Numbers appear once your ad starts running.',
              textAlign: TextAlign.center,
              style: type.caption.copyWith(color: colors.textSecondary),
            ),
          ),
        const SizedBox(height: AppSpaceTokens.s20),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Text(
            'Details',
            style: type.label.copyWith(color: colors.textPrimary),
          ),
        ),
        const SizedBox(height: AppSpaceTokens.s8),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: AppInfoRow(
            icon: AppIcons.megaphone,
            title: 'Placement',
            detail: placementsText(c.placements),
          ),
        ),
        if (c.startsAt != null)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: AppInfoRow(
              icon: AppIcons.calendar,
              title: 'Dates',
              detail: campaignDates(c),
            ),
          ),
      ],
    );
  }

  String _pausedLine(Campaign c) => switch (c.pausedReason) {
    'reports' ||
    'staff' ||
    'dispute' => 'We paused it while we look into it. People cannot see it.',
    _ when !buy => 'People cannot see it while it is paused.',
    _ => 'People cannot see it until you resume.',
  };
}

String _initial(DateTime d) => 'MTWTFSS'[d.weekday - 1];

String _weekday(DateTime d) => const <String>[
  'Mon',
  'Tue',
  'Wed',
  'Thu',
  'Fri',
  'Sat',
  'Sun',
][d.weekday - 1];

/// The seven days up to today, each with its reach (zero when the report has
/// no row for it).
List<ReportDay> _lastSeven(CampaignReport? report) {
  final today = DateTime.now();
  final byDay = <String, ReportDay>{
    for (final d in report?.days ?? const <ReportDay>[])
      '${d.day.year}-${d.day.month}-${d.day.day}': d,
  };
  return <ReportDay>[
    for (var i = 6; i >= 0; i--)
      () {
        final day = DateTime(today.year, today.month, today.day - i);
        return byDay['${day.year}-${day.month}-${day.day}'] ??
            ReportDay(day: day, impressions: 0, reach: 0, clicks: 0);
      }(),
  ];
}
