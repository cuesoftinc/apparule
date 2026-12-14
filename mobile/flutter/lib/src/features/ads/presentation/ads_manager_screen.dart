import 'dart:async';

import 'package:apparule/src/core/data/api_errors.dart';
import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/paging/paged_children_view.dart';
import 'package:apparule/src/core/paging/paged_state.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/adaptive/pane_back.dart';
import 'package:apparule/src/core/ui/adaptive/split_panes.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/app_screen.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/campaign_row.dart';
import 'package:apparule/src/core/ui/chip.dart';
import 'package:apparule/src/core/ui/empty_state.dart';
import 'package:apparule/src/core/ui/header.dart';
import 'package:apparule/src/core/ui/scroll_inset.dart';
import 'package:apparule/src/core/ui/skeleton.dart';
import 'package:apparule/src/core/ui/skeleton_row.dart';
import 'package:apparule/src/core/ui/stat.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/core/utils/formats.dart';
import 'package:apparule/src/core/utils/seed_media.dart';
import 'package:apparule/src/features/ads/data/ads_repository.dart';
import 'package:apparule/src/features/ads/domain/ads_models.dart';
import 'package:apparule/src/features/ads/domain/campaign.dart';
import 'package:apparule/src/features/ads/presentation/ads_campaign_screen.dart';
import 'package:apparule/src/features/ads/presentation/ads_providers.dart';
import 'package:apparule/src/features/ads/presentation/ads_text.dart';
import 'package:apparule/src/features/capabilities/data/capabilities.dart';
import 'package:apparule/src/features/capabilities/presentation/capability_gate.dart';
import 'package:apparule/src/features/profile/presentation/you_layout.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// The totals over the last 30 days that the Ads Manager stat row shows.
class AdsTotals {
  const AdsTotals({
    required this.reached,
    required this.clicks,
    required this.active,
  });

  final int reached;
  final int clicks;
  final int active;
}

/// Reach and clicks summed over every campaign's report, and the running count.
final FutureProvider<AdsTotals> adsTotalsProvider =
    FutureProvider.autoDispose<AdsTotals>((ref) async {
      final repo = ref.watch(adsRepositoryProvider);
      final campaigns = await repo.campaigns();
      final paid = campaigns.where((c) => c.paid).take(20).toList();
      final reports = await Future.wait(<Future<CampaignReport>>[
        for (final c in paid) repo.report(c.id),
      ]);
      var reached = 0;
      var clicks = 0;
      for (final report in reports) {
        reached += report.reach;
        clicks += report.clicks;
      }
      return AdsTotals(
        reached: reached,
        clicks: clicks,
        active: campaigns
            .where((c) => c.status == CampaignStatus.active)
            .length,
      );
    });

enum _Filter { all, active, scheduled, ended }

/// Ads Manager: the stat row, the status filter and a row per campaign, with
/// New Campaign pinned at the bottom on a phone and directly under the rows
/// on an iPad window (the Figma iPad Ads Manager frames). States: loading
/// skeleton, empty, error with retry, no access (not a designer, or under 18)
/// and populated.
///
/// On an expanded window the list stands beside the open campaign (Figma
/// Ads Manager landscape, 127-1097); [openId] is the campaign a Campaign
/// Detail link opened. A medium window lays the rows in two columns.
class AdsManagerScreen extends ConsumerStatefulWidget {
  const AdsManagerScreen({this.openId, super.key});

  /// The campaign shown beside the list on an expanded window.
  final String? openId;

  @override
  ConsumerState<AdsManagerScreen> createState() => _AdsManagerScreenState();
}

class _AdsManagerScreenState extends ConsumerState<AdsManagerScreen> {
  _Filter _filter = _Filter.all;
  String? _selected;

  /// Where [buy] is off (a store build) Scheduled lists only paid ads that
  /// will run: nothing in that build can pay for one in review or approved.
  bool _matches(Campaign c, {required bool buy}) => switch (_filter) {
    _Filter.all => true,
    _Filter.active =>
      c.status == CampaignStatus.active || c.status == CampaignStatus.paused,
    _Filter.scheduled when !buy =>
      c.status == CampaignStatus.scheduled ||
          (c.status == CampaignStatus.approved && c.paid),
    _Filter.scheduled =>
      c.status == CampaignStatus.scheduled ||
          c.status == CampaignStatus.approved ||
          c.status == CampaignStatus.inReview,
    _Filter.ended =>
      c.status == CampaignStatus.ended ||
          c.status == CampaignStatus.budgetUsed ||
          c.status == CampaignStatus.cancelled,
  };

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(adsCampaignsProvider);
    // Without the ad checks no campaign can be submitted, and a store build
    // that may not sell promotion starts none: existing campaigns stay
    // readable with no way to buy. It says a part is off only once the
    // server has said so this session.
    final ads = ref.capabilityAnswer(Capability.adsMedia);
    final buy = ref.capabilityAllows(Capability.buyPromotion);
    final adsOn = ads == CapabilityAnswer.on && buy;
    final denied = state.hasError && isNoAccess(state.error!);
    final minor =
        denied &&
        state.error is NoAccessError &&
        (state.error! as NoAccessError).reason == 'age_band';
    final campaigns = state.value?.items;
    final wideWindow =
        context.windowClass.isExpanded && !PaneBack.inPane(context);
    final panes =
        wideWindow && campaigns != null && campaigns.any(_opensDetail);
    // Loading on a window that shows the detail beside the list: the
    // loading drawing keeps both panes, as the loaded page has them.
    final loadingPanes = wideWindow && state.isLoading && campaigns == null;
    // The campaign beside the list is one the filtered list shows: the
    // chosen one, else the routed one, else the first; a routed campaign
    // the loaded pages do not hold yet stays open (N222's class).
    final shown = <Campaign>[
      for (final c in campaigns ?? const <Campaign>[])
        if (_matches(c, buy: buy) && _opensDetail(c)) c,
    ];
    bool showing(String? id) => shown.any((c) => c.id == id);
    final routed = widget.openId;
    final open = !panes
        ? null
        : showing(_selected)
        ? _selected
        : routed != null &&
              (campaigns.any((c) => c.id == routed && _matches(c, buy: buy)) ||
                  !campaigns.any((c) => c.id == routed))
        ? routed
        : shown.firstOrNull?.id;
    final create = denied || !adsOn
        ? const <Widget>[]
        : <Widget>[
            Button(
              label: context.l10n.adsNewCampaign,
              icon: AppIcons.plus,
              expand: true,
              onPressed: () => const AdsCreateRoute().push<void>(context),
            ),
          ];
    // An iPad window: New Campaign directly under the rows, so no band of
    // ground stands between the list and a button at the window's foot.
    final inline = isYouWide(context);
    final manager = AppScreen(
      title: context.l10n.adsManagerTitle,
      onBack: () =>
          context.canPop() ? context.pop() : const ProfileRoute().go(context),
      backLabel: context.l10n.screenBackLabel,
      headerActionWidth: 96,
      // Receipts are what was paid; a store build shows status and results.
      headerAction: denied || !buy
          ? null
          : AppHeaderAction(
              label: context.l10n.adsReceipts,
              onPressed: () => const AdReceiptsRoute().push<void>(context),
            ),
      actionPlacement: AppActionPlacement.endOfContent,
      actions: inline || campaigns == null || campaigns.isEmpty
          ? const <Widget>[]
          : create,
      body: switch (state) {
        AsyncValue(:final value?) when value.items.isEmpty && !value.hasMore =>
          switch (ads) {
            CapabilityAnswer.pending => const _Skeleton(),
            CapabilityAnswer.unreachable => const CapabilityRetryBody(),
            CapabilityAnswer.on || CapabilityAnswer.off => YouStatePicture(
              picture: YouStatePictures.looks,
              child: EmptyStateBody(
                kind: EmptyStateKind.adsNoCampaigns,
                title: buy ? null : context.l10n.adsNoCampaignsTitle,
                body: adsOn
                    ? null
                    : buy
                    ? context.l10n.adsBoostSoon
                    : context.l10n.adsBoostOff,
                onCta: adsOn
                    ? () => const AdsCreateRoute().push<void>(context)
                    : null,
              ),
            ),
          },
        AsyncValue(:final value?) => _Body(
          page: value,
          campaigns: value.items.where((c) => _matches(c, buy: buy)).toList(),
          filter: _filter,
          onFilter: (f) => setState(() => _filter = f),
          open: open,
          onOpen: panes ? (id) => setState(() => _selected = id) : null,
          actions: inline ? create : const <Widget>[],
        ),
        AsyncError() when minor => const EmptyStateBody(
          kind: EmptyStateKind.adsMinor,
        ),
        AsyncError() when denied => EmptyStateBody(
          kind: EmptyStateKind.adsDesignerOnly,
          onCta: () => const DesignerOnboardingRoute().push<void>(context),
        ),
        AsyncError() => YouLoadFailed(
          picture: YouStatePictures.looks,
          message: context.l10n.adsLoadFailed,
          retryLabel: context.l10n.screenRetry,
          onRetry: () => ref.invalidate(adsCampaignsProvider),
        ),
        _ => const _Skeleton(),
      },
    );
    if (!panes && !loadingPanes) return YouInset(child: manager);
    return SplitPanes(
      // The list grows with large text so its rows keep their badge.
      primaryWidth: (width) {
        final least = YouMetrics.scaledMin(context, 340);
        final floor = least < width / 2 ? least : width / 2;
        final roof = floor > 420 ? floor : 420.0;
        return (width * 0.38).clamp(floor, roof).roundToDouble();
      },
      primary: manager,
      secondary: panes
          ? (open == null
                // The filter shows no campaign: the list says so.
                ? const SizedBox.expand()
                : PaneBack(
                    onBack: () {},
                    child: KeyedSubtree(
                      key: ValueKey<String>(open),
                      child: AdsCampaignScreen(id: open),
                    ),
                  ))
          : const SafeArea(
              bottom: false,
              child: Padding(
                padding: EdgeInsets.only(top: 56),
                child: CampaignDetailSkeleton(),
              ),
            ),
    );
  }
}

/// A campaign that opens Campaign Detail (the others open their review).
bool _opensDetail(Campaign c) => !campaignAtReview(c);

/// The Ads Manager loading in the loaded layout: the 30-day line, the three
/// stats, the filter chips and four campaign rows.
class _Skeleton extends StatelessWidget {
  const _Skeleton();

  static const Widget _stat = Expanded(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: AppSpaceTokens.s8,
      children: <Widget>[
        Skeleton.block(width: 72, height: 12),
        Skeleton.block(width: 40, height: 20),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final pill = context.appRadii.pill;
    const side = EdgeInsets.symmetric(horizontal: AppSpaceTokens.s20);
    return ExcludeSemantics(
      child: ListView(
        physics: const NeverScrollableScrollPhysics(),
        padding: appScrollPadding(
          context,
          const EdgeInsets.only(bottom: AppSpaceTokens.s24),
        ),
        children: <Widget>[
          const Padding(
            padding: side,
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: Skeleton.block(width: 120, height: 14),
            ),
          ),
          const SizedBox(height: AppSpaceTokens.s24),
          const Padding(
            padding: side,
            child: Row(children: <Widget>[_stat, _stat, _stat]),
          ),
          const SizedBox(height: AppSpaceTokens.s20),
          SizedBox(
            height: 40,
            child: Padding(
              padding: side,
              child: Row(
                spacing: AppSpaceTokens.s8,
                children: <Widget>[
                  Skeleton.block(width: 56, height: 40, radius: pill),
                  Skeleton.block(width: 96, height: 40, radius: pill),
                  Skeleton.block(width: 128, height: 40, radius: pill),
                ],
              ),
            ),
          ),
          const SizedBox(height: AppSpaceTokens.s12),
          YouColumns(
            minColumn: 320,
            maxColumns:
                context.windowClass.isExpanded && !PaneBack.inPane(context)
                ? 1
                : 2,
            gap: AppSpaceTokens.s8,
            children: <Widget>[
              for (var i = 0; i < 4; i++)
                const SkeletonRow(kind: SkeletonRowKind.campaign),
            ],
          ),
          if (isYouWide(context)) ...<Widget>[
            const SizedBox(height: AppSpaceTokens.s24),
            Padding(
              padding: side,
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: Skeleton.block(width: 280, height: 48, radius: pill),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _Body extends ConsumerWidget {
  const _Body({
    required this.page,
    required this.campaigns,
    required this.filter,
    required this.onFilter,
    this.open,
    this.onOpen,
    this.actions = const <Widget>[],
  });

  final PagedState<Campaign> page;
  final List<Campaign> campaigns;

  /// The page's buttons drawn under the rows (an iPad window).
  final List<Widget> actions;
  final _Filter filter;
  final ValueChanged<_Filter> onFilter;

  /// The campaign open beside the list (expanded panes).
  final String? open;

  /// Set in panes: a detail campaign opens beside the list.
  final ValueChanged<String>? onOpen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final totals = ref.watch(adsTotalsProvider).value;
    final type = context.appType;
    final colors = context.appColors;
    String filterLabel(_Filter f) => switch (f) {
      _Filter.all => context.l10n.adsFilterAll,
      _Filter.active => context.l10n.adsStatusActive,
      _Filter.scheduled => context.l10n.adsStatusScheduled,
      _Filter.ended => context.l10n.adsStatusEnded,
    };
    Widget row(Campaign c) {
      final selected = c.id == open;
      final rowWidget = CampaignRow(
        name: c.name,
        status: campaignRowStatus(c.status),
        statusLabel: campaignStatusLabel(context.l10n, c),
        spendLine: campaignSpendLine(
          context.l10n,
          c,
          buy: ref.capabilityAllows(Capability.buyPromotion),
        ),
        image: seedMediaImageOrNull(
          c.mediaUrl ??
              (c.creative.mediaAsset.isEmpty ? null : c.creative.mediaAsset),
          width: ImageWidth.thumb,
        ),
        onPressed: () {
          final opener = onOpen;
          if (opener != null && _opensDetail(c)) return opener(c.id);
          unawaited(
            campaignAtReview(c)
                ? CampaignReviewRoute(id: c.id).push<void>(context)
                : AdsCampaignRoute(id: c.id).push<void>(context),
          );
        },
      );
      if (!selected) return rowWidget;
      return DecoratedBox(
        decoration: BoxDecoration(
          color: colors.bgRaised,
          borderRadius: BorderRadius.circular(context.appRadii.md),
        ),
        child: rowWidget,
      );
    }

    final notifier = ref.read(adsCampaignsProvider.notifier);
    return PagedChildrenView<Campaign>(
      state: page,
      skeleton: const SkeletonRow(kind: SkeletonRowKind.campaign),
      notifier: notifier,
      onRefresh: () async {
        ref.invalidate(adsTotalsProvider);
        await notifier.refresh();
      },
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpaceTokens.s20,
            0,
            AppSpaceTokens.s20,
            0,
          ),
          child: Text(
            context.l10n.adsLast30Days,
            style: type.caption.copyWith(color: colors.textSecondary),
          ),
        ),
        const SizedBox(height: AppSpaceTokens.s24),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpaceTokens.s20),
          child: Row(
            children: <Widget>[
              Expanded(
                child: AppStat(
                  label: context.l10n.copy015,
                  value: totals == null ? '–' : formatCount(totals.reached),
                ),
              ),
              Expanded(
                child: AppStat(
                  label: context.l10n.copy016,
                  value: totals == null ? '–' : formatCount(totals.clicks),
                ),
              ),
              Expanded(
                child: AppStat(
                  label: context.l10n.connectStateActive,
                  value: totals == null ? '–' : '${totals.active}',
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpaceTokens.s20),
        SizedBox(
          height: 40,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpaceTokens.s20,
            ),
            children: <Widget>[
              for (final f in _Filter.values) ...<Widget>[
                AppChip(
                  label: filterLabel(f),
                  selected: f == filter,
                  onPressed: () => onFilter(f),
                ),
                const SizedBox(width: AppSpaceTokens.s8),
              ],
            ],
          ),
        ),
        const SizedBox(height: AppSpaceTokens.s12),
        if (campaigns.isEmpty)
          Padding(
            padding: const EdgeInsets.all(AppSpaceTokens.s24),
            child: Text(
              context.l10n.adsNoCampaignsHere,
              textAlign: TextAlign.center,
              style: type.body.copyWith(color: colors.textSecondary),
            ),
          ),
        YouColumns(
          minColumn: 320,
          maxColumns: onOpen == null ? 2 : 1,
          gap: AppSpaceTokens.s8,
          children: <Widget>[for (final c in campaigns) row(c)],
        ),
        const AppScreenTail(),
        if (actions.isNotEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpaceTokens.s20,
            ),
            child: youInlineActions(actions),
          ),
      ],
    );
  }
}
