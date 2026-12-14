import 'package:apparule/src/core/async/run_action.dart';
import 'package:apparule/src/core/data/api_errors.dart';
import 'package:apparule/src/core/data/not_found.dart';
import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/adaptive/pane_back.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/app_screen.dart';
import 'package:apparule/src/core/ui/banner.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/campaign_parts.dart';
import 'package:apparule/src/core/ui/empty_state.dart';
import 'package:apparule/src/core/ui/header.dart';
import 'package:apparule/src/core/ui/info_row.dart';
import 'package:apparule/src/core/ui/scroll_inset.dart';
import 'package:apparule/src/core/ui/skeleton.dart';
import 'package:apparule/src/core/ui/stat.dart';
import 'package:apparule/src/core/ui/state_message.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/core/utils/formats.dart';
import 'package:apparule/src/core/utils/money.dart';
import 'package:apparule/src/core/utils/seed_media.dart';
import 'package:apparule/src/features/ads/data/ads_repository.dart';
import 'package:apparule/src/features/ads/domain/ads_models.dart';
import 'package:apparule/src/features/ads/domain/campaign.dart';
import 'package:apparule/src/features/ads/presentation/ads_manager_screen.dart';
import 'package:apparule/src/features/ads/presentation/ads_parts.dart';
import 'package:apparule/src/features/ads/presentation/ads_providers.dart';
import 'package:apparule/src/features/ads/presentation/ads_text.dart';
import 'package:apparule/src/features/ads/presentation/campaign_review_screen.dart';
import 'package:apparule/src/features/capabilities/data/capabilities.dart';
import 'package:apparule/src/features/profile/presentation/you_layout.dart';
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
    final inPane = PaneBack.inPane(context);
    // An expanded window opens the campaign beside the Ads Manager list.
    if (context.windowClass.isExpanded && !inPane) {
      return AdsManagerScreen(openId: id);
    }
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
    // An iPad window: the buttons directly under the details (the Figma
    // iPad Campaign Detail), never pinned at the foot of a tall pane with a
    // band of ground above them.
    final inline = isYouWide(context);
    final screen = AppScreen(
      title: context.l10n.adsCampaignDetail,
      onBack: inPane
          ? null
          : () => context.canPop()
                ? context.pop()
                : const AdsManagerRoute().go(context),
      backLabel: context.l10n.screenBackLabel,
      headerAction: live
          ? AppHeaderAction(
              label: context.l10n.broadcastEnd,
              onPressed: () => AdEndRoute(id: id).push<void>(context),
            )
          : null,
      actionPlacement: AppActionPlacement.endOfContent,
      actions: campaign == null || inline || state is! AsyncData
          ? const <Widget>[]
          : youActions(context, _actions(context, ref, campaign)),
      body: switch (state) {
        AsyncData(:final value) => _Body(
          campaign: value,
          buy: buy,
          actions: inline ? _actions(context, ref, value) : const <Widget>[],
        ),
        AsyncError(:final error)
            when isNoAccess(error) || error is NotFoundError =>
          const EmptyStateBody(kind: EmptyStateKind.adsDesignerOnly),
        AsyncError(:final error) => Center(
          child: StateMessage.loadFailed(
            context,
            offline: error is DioException && error.response == null,
            message: context.l10n.adsLoadFailed,
            onRetry: () => ref.invalidate(adsCampaignProvider(id)),
          ),
        ),
        _ => const CampaignDetailSkeleton(),
      },
    );
    if (inPane) return screen;
    // A medium iPad window (portrait): the campaign's own picture as the
    // page's band, as its Review, Payment, End and Add Budget pages show it
    // (C84), the detail under it at its own height.
    if (isYouFormWide(context) && campaign != null) {
      return YouMediaScaffold(
        media: YouCoverImage(
          image: campaignImage(campaign, width: ImageWidth.card),
        ),
        child: screen,
      );
    }
    return YouInset(child: screen);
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
      label: context.l10n.adsAddBudget,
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
            label: context.l10n.adsResumeCampaign,
            expand: true,
            onPressed: () => act(() => repo.resume(id)),
          ),
        addBudget,
      ],
      CampaignStatus.active => <Widget>[
        addBudget,
        Button(
          label: context.l10n.adsPauseCampaign,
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

/// Campaign Detail's loading drawing, also the detail pane's while Ads
/// Manager loads beside it on an iPad window.
class CampaignDetailSkeleton extends StatelessWidget {
  const CampaignDetailSkeleton({super.key});

  static const Widget _stat = Expanded(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: AppSpaceTokens.s8,
      children: <Widget>[
        Skeleton.block(width: 72, height: 12),
        Skeleton.block(width: 48, height: 24),
      ],
    ),
  );

  static const Widget _lines = Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    spacing: AppSpaceTokens.s8,
    children: <Widget>[
      Skeleton.block(width: 100, height: 14),
      Skeleton.block(width: double.infinity, height: 12),
      Skeleton.block(width: 220, height: 12),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final radii = context.appRadii;
    return ExcludeSemantics(
      child: ListView(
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
          Row(
            spacing: AppSpaceTokens.s12,
            children: <Widget>[
              Skeleton.block(width: 56, height: 56, radius: radii.sm),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: AppSpaceTokens.s8,
                  children: <Widget>[
                    Skeleton.block(width: 200, height: 14),
                    Skeleton.block(width: 120, height: 24, radius: 12),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpaceTokens.s12),
          const Skeleton.block(width: 240, height: 12),
          const SizedBox(height: AppSpaceTokens.s8),
          const Skeleton.block(width: double.infinity, height: 6, radius: 3),
          const SizedBox(height: AppSpaceTokens.s24),
          const Row(children: <Widget>[_stat, _stat, _stat]),
          const SizedBox(height: AppSpaceTokens.s24),
          _lines,
          const SizedBox(height: AppSpaceTokens.s16),
          Skeleton.block(
            width: double.infinity,
            height: 120,
            radius: radii.md,
          ),
          const SizedBox(height: AppSpaceTokens.s16),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: <Widget>[
              for (var i = 0; i < 7; i++)
                const Skeleton.block(width: 28, height: 28),
            ],
          ),
          const SizedBox(height: AppSpaceTokens.s24),
          _lines,
          const SizedBox(height: AppSpaceTokens.s24),
          Skeleton.block(
            width: double.infinity,
            height: 48,
            radius: radii.pill,
          ),
          const SizedBox(height: AppSpaceTokens.s8),
          Skeleton.block(
            width: double.infinity,
            height: 48,
            radius: radii.pill,
          ),
        ],
      ),
    );
  }
}

class _Body extends ConsumerWidget {
  const _Body({
    required this.campaign,
    required this.buy,
    this.actions = const <Widget>[],
  });

  final Campaign campaign;

  /// The page's buttons drawn under the details (an iPad window).
  final List<Widget> actions;

  /// Whether this build may sell promotion; without it a paused ad is not
  /// told to resume, which it cannot do here.
  final bool buy;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = campaign;
    final report = ref.watch(adsReportProvider(c.id)).value;
    final fraction = c.spendFraction.clamp(0, 1).toDouble();
    final percent = '${(fraction * 100).round()}%';
    final days = _lastSeven(report);
    final values = <int>[for (final d in days) d.reach];
    final hasData = values.any((v) => v > 0);
    var selected = values.length - 1;
    var best = -1;
    for (var i = 0; i < values.length; i++) {
      if (values[i] >= best && values[i] > 0) {
        best = values[i];
        selected = i;
      }
    }
    final day = days[selected].day;
    // A medium iPad window (portrait, not in the Ads Manager pane): the
    // spend and totals sit beside the details above the chart (C84); the
    // chart keeps a readable height, never stretched to fill the page.
    final portraitPage = isYouWide(context) && !PaneBack.inPane(context);
    return Builder(
      builder: (context) => _list(
        context,
        c,
        report: report,
        fraction: fraction,
        percent: percent,
        days: days,
        values: values,
        hasData: hasData,
        selected: selected,
        day: day,
        chartHeight: portraitPage ? 200 : null,
      ),
    );
  }

  Widget _list(
    BuildContext context,
    Campaign c, {
    required CampaignReport? report,
    required double fraction,
    required String percent,
    required List<ReportDay> days,
    required List<int> values,
    required bool hasData,
    required int selected,
    required DateTime day,
    required double? chartHeight,
  }) {
    final colors = context.appColors;
    final type = context.appType;
    final page = chartHeight != null;
    // Only an ad that runs, or one this build can resume, gets numbers later.
    final runs =
        c.status == CampaignStatus.scheduled ||
        c.status == CampaignStatus.active ||
        (buy && c.status == CampaignStatus.paused);
    // A store build names no amount, only how much has run.
    final spent = buy
        ? context.l10n.adsSpentOfBudget(
            formatMoney(c.spentMinor, currency: c.currency),
            formatMoney(c.budgetMinor, currency: c.currency),
          )
        : context.l10n.adsBudgetSpent;
    final chart = Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpaceTokens.s20),
      child: DailyChart(
        title: context.l10n.copy011,
        caption: hasData
            ? context.l10n.adsChartDay(
                adsWeekdayShort(context.l10n, day),
                formatDayMonth(day),
                formatCount(values[selected]),
              )
            : runs
            ? context.l10n.adsChartWaiting
            : context.l10n.adsChartNoReach,
        values: values,
        labels: <String>[
          for (final d in days) adsWeekdayInitial(context.l10n, d.day),
        ],
        selected: hasData ? selected : -1,
        height: chartHeight ?? 160,
      ),
    );
    final noReach = Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpaceTokens.s20,
        AppSpaceTokens.s12,
        AppSpaceTokens.s20,
        0,
      ),
      child: Text(
        context.l10n.adsNoReachYet,
        textAlign: TextAlign.center,
        style: type.caption.copyWith(color: colors.textSecondary),
      ),
    );
    final details = <Widget>[
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: AppSpaceTokens.s20),
        child: Text(
          context.l10n.adsDetails,
          style: type.label.copyWith(color: colors.textPrimary),
        ),
      ),
      const SizedBox(height: AppSpaceTokens.s8),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: AppSpaceTokens.s20),
        child: AppInfoRow(
          icon: AppIcons.megaphone,
          title: context.l10n.copy012,
          detail: placementsText(context.l10n, c.placements),
        ),
      ),
      if (c.startsAt != null)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpaceTokens.s20),
          child: AppInfoRow(
            icon: AppIcons.calendar,
            title: context.l10n.copy013,
            detail: campaignDates(context.l10n, c),
          ),
        ),
    ];
    final list = ListView(
      shrinkWrap: actions.isNotEmpty,
      padding: appScrollPadding(
        context,
        const EdgeInsets.only(bottom: AppSpaceTokens.s24),
      ),
      children: <Widget>[
        CampaignHeaderRow(campaign: c, onPressed: campaignRowTap(context, c)),
        if (c.status == CampaignStatus.paused)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpaceTokens.s20,
              0,
              AppSpaceTokens.s20,
              AppSpaceTokens.s12,
            ),
            child: AppBannerRow(
              icon: AppIcons.alert,
              title: context.l10n.copy014,
              message: _pausedLine(context, c),
              tone: BannerTone.warn,
            ),
          ),
        if (page) ...<Widget>[
          // The spend and totals beside the details, then the chart across.
          YouColumns(
            maxColumns: 2,
            gap: 0,
            children: <Widget>[
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpaceTokens.s20,
                    ),
                    child: SpendBar(
                      spentLabel: spent,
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
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpaceTokens.s20,
                    ),
                    child: Row(
                      children: <Widget>[
                        Expanded(
                          child: AppStat(
                            label: context.l10n.copy015,
                            value: formatCount(report?.reach ?? 0),
                          ),
                        ),
                        Expanded(
                          child: AppStat(
                            label: context.l10n.copy016,
                            value: formatCount(report?.clicks ?? 0),
                          ),
                        ),
                        Expanded(
                          child: c.postId == null
                              ? AppStat(
                                  label: context.l10n.copy017,
                                  value: formatCount(report?.impressions ?? 0),
                                )
                              : AppStat(
                                  label: context.l10n.copy018,
                                  value: formatCount(report?.saves ?? 0),
                                ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: AppSpaceTokens.s20),
                ],
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: details,
              ),
            ],
          ),
          const SizedBox(height: AppSpaceTokens.s12),
          chart,
          if (!hasData && runs) noReach,
        ] else ...<Widget>[
          // The pane and the phone: the spend and totals beside the chart
          // where they fit, the details under them.
          YouColumns(
            maxColumns: 2,
            gap: 0,
            children: <Widget>[
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpaceTokens.s20,
                    ),
                    child: SpendBar(
                      spentLabel: spent,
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
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpaceTokens.s20,
                    ),
                    child: Row(
                      children: <Widget>[
                        Expanded(
                          child: AppStat(
                            label: context.l10n.copy015,
                            value: formatCount(report?.reach ?? 0),
                          ),
                        ),
                        Expanded(
                          child: AppStat(
                            label: context.l10n.copy016,
                            value: formatCount(report?.clicks ?? 0),
                          ),
                        ),
                        Expanded(
                          child: c.postId == null
                              ? AppStat(
                                  label: context.l10n.copy017,
                                  value: formatCount(report?.impressions ?? 0),
                                )
                              : AppStat(
                                  label: context.l10n.copy018,
                                  value: formatCount(report?.saves ?? 0),
                                ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: AppSpaceTokens.s20),
                ],
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[chart, if (!hasData && runs) noReach],
              ),
            ],
          ),
          const SizedBox(height: AppSpaceTokens.s20),
          ...details,
        ],
        const AppScreenTail(),
      ],
    );
    if (actions.isEmpty) return list;
    return youActionsUnder(list: list, buttons: actions);
  }

  String _pausedLine(BuildContext context, Campaign c) =>
      switch (c.pausedReason) {
        'reports' || 'staff' || 'dispute' => context.l10n.adsPausedInReview,
        _ when !buy => context.l10n.adsPausedStore,
        _ => context.l10n.adsPausedUntilResume,
      };
}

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
