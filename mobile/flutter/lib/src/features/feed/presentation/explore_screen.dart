import 'dart:async' show unawaited;

import 'package:apparule/src/core/async/run_action.dart';
import 'package:apparule/src/core/data/persistence_service.dart';
import 'package:apparule/src/core/data/reference_repository.dart';
import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/core/ui/app_haptics.dart';
import 'package:apparule/src/core/ui/chip_row.dart';
import 'package:apparule/src/core/ui/edge_resist_physics.dart';
import 'package:apparule/src/core/ui/flat_list.dart';
import 'package:apparule/src/core/ui/gradient_refresh_spinner.dart';
import 'package:apparule/src/core/ui/live_tile.dart';
import 'package:apparule/src/core/ui/person_row.dart';
import 'package:apparule/src/core/ui/reel_grid_tile.dart';
import 'package:apparule/src/core/ui/scroll_inset.dart';
import 'package:apparule/src/core/ui/search_field.dart';
import 'package:apparule/src/core/ui/skeleton.dart';
import 'package:apparule/src/core/ui/state_message.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/core/utils/formats.dart';
import 'package:apparule/src/core/utils/price_conversion.dart';
import 'package:apparule/src/core/utils/seed_media.dart';
import 'package:apparule/src/features/capabilities/data/capabilities.dart';
import 'package:apparule/src/features/feed/domain/designer_summary.dart';
import 'package:apparule/src/features/feed/domain/explore_results.dart';
import 'package:apparule/src/features/feed/domain/post.dart';
import 'package:apparule/src/features/feed/presentation/explore_filter_sheet.dart';
import 'package:apparule/src/features/feed/presentation/explore_filters.dart';
import 'package:apparule/src/features/feed/presentation/explore_view_model.dart';
import 'package:apparule/src/features/feed/presentation/designer_row.dart';
import 'package:apparule/src/features/feed/presentation/feed_page_layout.dart';
import 'package:apparule/src/features/live_events/presentation/runway_rail.dart';
import 'package:apparule/src/features/profile/presentation/follow_list_view_model.dart';
import 'package:apparule/src/features/profile/presentation/unfollow_confirm_sheet.dart';
import 'package:apparule/src/features/reels/data/reel_repository.dart';
import 'package:apparule/src/features/reels/domain/reel.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

/// Recent-searches cap — web `RECENT_MAX` parity.
const int _recentMax = 5;

/// The result tabs a search shows, in the Figma Chip Row order.
enum _Scope { top, looks, designers, reels, live }

/// The Reels a search matches.
// The family provider type has no public name.
// ignore: specify_nonobvious_property_types
final discoverReelsProvider = FutureProvider.autoDispose
    .family<List<Reel>, String>((ref, query) async {
      final needle = query.trim().toLowerCase();
      final all = await ref.watch(reelRepositoryProvider).reels();
      return <Reel>[
        for (final reel in all)
          if (reel.caption.toLowerCase().contains(needle) ||
              reel.designer.toLowerCase().contains(needle) ||
              reel.displayName.toLowerCase().contains(needle))
            reel,
      ];
    });

/// Discover: the Figma `Discover` frames. The search field, the category
/// chips, the Runways and Events rail over the Looks grid, and the search
/// results (designers and looks) with their empty, loading and error states.
/// The search field grows the recent-searches list on focus (D36) and the
/// scroller pull-refreshes (MI-5, D25).
class ExploreScreen extends ConsumerStatefulWidget {
  const ExploreScreen({super.key});

  @override
  ConsumerState<ExploreScreen> createState() => _ExploreScreenState();
}

class _ExploreScreenState extends ConsumerState<ExploreScreen> {
  final TextEditingController _search = TextEditingController();
  final FocusNode _searchFocus = FocusNode();
  String _query = '';
  ExploreFilters _filters = const ExploreFilters();
  bool _openingFilters = false;
  _Scope _scope = _Scope.top;
  List<String> _recent = <String>[];

  @override
  void initState() {
    super.initState();
    _searchFocus.addListener(_onSearchChrome);
    _search.addListener(_onSearchChrome);
    unawaited(_loadRecent());
  }

  void _onSearchChrome() => setState(() {});

  Future<void> _loadRecent() async {
    // Best-effort local view preference (web localStorage parity) — a
    // storage failure just means an empty list.
    try {
      final recent = await ref
          .read(persistenceServiceProvider)
          .readRecentSearches();
      if (mounted) setState(() => _recent = recent);
    } on Object {
      // Storage unavailable — the list simply won't persist.
    }
  }

  @override
  void dispose() {
    _search.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  void _submit(String value) {
    final query = value.trim();
    setState(() {
      _query = query;
      _scope = _Scope.top;
    });
    if (query.isEmpty) return;
    // Newest first, deduped, capped at 5 (web `submit` parity).
    final next = <String>[
      query,
      ..._recent.where((term) => term != query),
    ].take(_recentMax).toList();
    setState(() => _recent = next);
    unawaited(_persistRecent(next));
  }

  Future<void> _persistRecent(List<String> terms) async {
    try {
      await ref.read(persistenceServiceProvider).writeRecentSearches(terms);
    } on Object {
      // Storage unavailable — the list simply won't persist.
    }
  }

  void _submitRecent(String term) {
    _search.text = term;
    _searchFocus.unfocus();
    _submit(term);
  }

  /// The search field's clear control or an emptied field.
  void _onSearchChanged(String text) {
    if (text.trim().isEmpty && _query.isNotEmpty) {
      setState(() {
        _query = '';
        _scope = _Scope.top;
      });
    }
  }

  void _clearFilters() {
    _search.clear();
    setState(() {
      _query = '';
      _scope = _Scope.top;
      _filters = const ExploreFilters();
    });
  }

  Future<void> _openFilters() async {
    final posts = ref
        .read(exploreViewModelProvider(query: _query, nearMe: _filters.fitsYou))
        .value
        ?.posts;
    final cities = <String>{
      for (final post in posts ?? const <Post>[]) ?post.designer.locality,
    }.toList()..sort();
    if (_openingFilters) return;
    _openingFilters = true;
    try {
      // The price row needs the rates and the viewer's currency: a failed
      // read leaves the row out (each provider asks again on its own).
      await readReference(ref, countriesProvider);
      final rates = await readReference(ref, fxRatesProvider);
      if (!mounted) return;
      final next = await showExploreFilterSheet(
        context,
        current: _filters,
        cities: cities,
        rates: rates,
        viewerCurrency: ref.read(viewerCurrencyProvider),
      );
      if (next != null && mounted) setState(() => _filters = next);
    } finally {
      _openingFilters = false;
    }
  }

  void _retry() {
    ref
      ..invalidate(exploreViewModelProvider)
      ..invalidate(runwayRailProvider)
      ..invalidate(discoverReelsProvider);
  }

  Future<void> _refresh() => runAction(context, () {
    _retry();
    return ref.read(runwayRailProvider.future);
  });

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.appColors;
    final type = context.appType;
    final searching = _query.isNotEmpty;
    final rail = ref.watch(runwayRailProvider);
    final explore = ref.watch(
      exploreViewModelProvider(query: _query, nearMe: _filters.fitsYou),
    );
    final showRecent =
        _searchFocus.hasFocus && _recent.isNotEmpty && _search.text.isEmpty;

    // The Reels and Live result tabs only where the deployment runs them.
    final scopes = <_Scope>[
      for (final scope in _Scope.values)
        if ((scope != _Scope.reels || ref.capabilityOn(Capability.reels)) &&
            (scope != _Scope.live || ref.capabilityOn(Capability.live)))
          scope,
    ];
    final scope = scopes.contains(_scope) ? _scope : _Scope.top;
    final labels = searching
        ? <String>[
            for (final scope in scopes)
              switch (scope) {
                _Scope.top => l10n.discoverChipTop,
                _Scope.looks => l10n.discoverChipLooks,
                _Scope.designers => l10n.discoverChipDesigners,
                _Scope.reels => l10n.discoverChipReels,
                _Scope.live => l10n.discoverChipLive,
              },
          ]
        : <String>[
            l10n.discoverChipFitsYou,
            l10n.discoverChipAll,
            l10n.discoverChipWomen,
            l10n.discoverChipMen,
            l10n.discoverChipAnkara,
            l10n.discoverChipAsoOke,
            l10n.discoverChipLagos,
          ];
    final selected = searching
        ? <int>{scopes.indexOf(scope)}
        : _filters.chipSelection;

    final framed = !context.windowClass.isCompact;
    final inset = _pageInset(context);
    final failed =
        (explore.hasError && !explore.isLoading) ||
        (rail.hasError && !rail.isLoading);
    final Widget body;
    if (failed) {
      body = _Centered(
        lift: framed ? _errorLift : 0,
        child: StateMessage(
          kind: StateMessageKind.error,
          icon: LucideIcons.circleAlert,
          title: l10n.discoverErrorTitle,
          body: l10n.discoverErrorBody,
          actionLabel: l10n.discoverErrorAction,
          onAction: _retry,
        ),
      );
    } else if (!explore.hasValue || !rail.hasValue) {
      body = const _DiscoverSkeleton();
    } else {
      body = GradientRefreshSpinner(
        onRefresh: _refresh,
        child: _Results(
          explore: explore.requireValue,
          rail: rail.requireValue,
          query: _query,
          filters: _filters,
          scope: scope,
          onClear: _clearFilters,
        ),
      );
    }

    return Scaffold(
      backgroundColor: colors.bgSurface,
      body: SafeArea(
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Padding(
              padding: EdgeInsets.fromLTRB(
                AppSpaceTokens.s16 + inset,
                AppSpaceTokens.s8,
                AppSpaceTokens.s16 + inset,
                AppSpaceTokens.s4,
              ),
              child: SearchField(
                controller: _search,
                focusNode: _searchFocus,
                hint: l10n.discoverSearchHint,
                filterLabel: l10n.discoverFilterLabel,
                clearLabel: l10n.exploreClearSearch,
                onChanged: _onSearchChanged,
                onSubmitted: _submit,
                onFilter: _openFilters,
              ),
            ),
            if (showRecent)
              Padding(
                padding: EdgeInsets.fromLTRB(
                  AppSpaceTokens.s16 + inset,
                  AppSpaceTokens.s4,
                  AppSpaceTokens.s16 + inset,
                  0,
                ),
                child: Semantics(
                  container: true,
                  label: l10n.exploreRecentSearches,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: colors.bgSurface,
                      border: Border.all(color: colors.lineHairline),
                      borderRadius: BorderRadius.circular(context.appRadii.md),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        for (final term in _recent)
                          AppTapArea(
                            onPressed: () => _submitRecent(term),
                            radius: BorderRadius.circular(context.appRadii.md),
                            semanticLabel: term,
                            builder: (context, state) => Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: AppSpaceTokens.s12,
                                vertical: AppSpaceTokens.s10,
                              ),
                              child: Text(
                                term,
                                style: type.body.copyWith(
                                  color: colors.textPrimary,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            if (!(framed && failed))
              Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: inset,
                  vertical: AppSpaceTokens.s8,
                ),
                child: ChipRow.filter(
                  labels: labels,
                  selected: selected,
                  onToggle: (i) => setState(() {
                    if (searching) {
                      _scope = scopes[i];
                    } else {
                      _filters = _filters.tapChip(i);
                    }
                  }),
                ),
              ),
            Expanded(child: body),
          ],
        ),
      ),
    );
  }
}

/// How far the iPad error frames sit above the middle of the area under the
/// search field (the Figma Error State is 48 higher than centred).
const double _errorLift = 48;

/// How far a phone part with its own 16 px sides sits in on a medium or
/// expanded window, so it lines up with the page margin (C84); none on a
/// phone.
double _pageInset(BuildContext context) =>
    context.windowClass.isCompact ? 0 : FeedPageLayout.phoneInset(context);

/// The photo grid's sides: the page margin on a medium or expanded window,
/// edge to edge on a phone.
double _gridSide(BuildContext context) =>
    context.windowClass.isCompact ? 0 : FeedPageLayout.margin(context);

/// The photo grid's columns on the one tile and gap (C86): the phone's
/// three, or [AdaptiveMetrics.gridColumns] on a medium or expanded window
/// (four in the Figma iPad Discover landscape frame).
int _columnsOf(BuildContext context) => context.windowClass.isCompact
    ? 3
    : AdaptiveMetrics.gridColumns(context.windowClass);

class _Centered extends StatelessWidget {
  const _Centered({required this.child, this.lift = 0});

  final Widget child;

  /// Raises the content this far above the middle.
  final double lift;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(bottom: 2 * lift + tabBarClearance(context)),
    child: Center(child: SingleChildScrollView(child: child)),
  );
}

/// The Figma `Loading Content`: three rail skeletons over two rows of the
/// picture grid's skeleton tiles.
class _DiscoverSkeleton extends StatelessWidget {
  const _DiscoverSkeleton();

  @override
  Widget build(BuildContext context) {
    final columns = _columnsOf(context);
    final inset = _pageInset(context);
    return CustomScrollView(
      physics: const NeverScrollableScrollPhysics(),
      slivers: <Widget>[
        SliverPadding(
          padding: const EdgeInsets.only(
            top: AppSpaceTokens.s8,
            bottom: AppSpaceTokens.s12,
          ),
          sliver: SliverToBoxAdapter(
            child: SizedBox(
              height: LiveTile.heightFor(LiveTile.phoneWidth),
              child: ListView(
                scrollDirection: Axis.horizontal,
                physics: const NeverScrollableScrollPhysics(),
                padding: EdgeInsets.symmetric(
                  horizontal: AppSpaceTokens.s16 + inset,
                ),
                children: <Widget>[
                  for (var i = 0; i < (inset > 0 ? 6 : 3); i++)
                    const Padding(
                      padding: EdgeInsets.only(right: AppSpaceTokens.s8),
                      child: LiveTileSkeleton(),
                    ),
                ],
              ),
            ),
          ),
        ),
        _gridSides(
          context,
          SliverGrid(
            gridDelegate: photoGridDelegate(columns: _columnsOf(context)),
            delegate: SliverChildBuilderDelegate(
              childCount: 2 * columns,
              (context, index) => const Skeleton(kind: SkeletonKind.tile),
            ),
          ),
        ),
      ],
    );
  }
}

/// [sliver] inside the photo grid's sides.
Widget _gridSides(BuildContext context, Widget sliver) => SliverPadding(
  padding: EdgeInsets.symmetric(horizontal: _gridSide(context)),
  sliver: sliver,
);

class _Results extends ConsumerWidget {
  const _Results({
    required this.explore,
    required this.rail,
    required this.query,
    required this.filters,
    required this.scope,
    required this.onClear,
  });

  final ExploreResults explore;
  final List<RunwayCard> rail;
  final String query;
  final ExploreFilters filters;
  final _Scope scope;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final searching = query.isNotEmpty;
    final posts = filters.apply(
      explore.posts,
      searching: searching,
      rates: ref.watch(fxRatesProvider).value,
    );

    // Top-edge overscroll drives the MI-5 spinner on both platforms.
    const physics = EdgeResistPhysics(parent: AlwaysScrollableScrollPhysics());
    final inset = appScrollPadding(context, EdgeInsets.zero);

    Widget scroll(List<Widget> slivers) => CustomScrollView(
      physics: physics,
      slivers: <Widget>[
        ...slivers,
        SliverPadding(padding: inset),
      ],
    );

    Widget empty() => _Centered(
      child: StateMessage(
        kind: StateMessageKind.empty,
        icon: LucideIcons.search,
        title: l10n.discoverEmptyTitle,
        body: l10n.discoverEmptyBody,
        actionLabel: l10n.discoverEmptyAction,
        onAction: onClear,
      ),
    );

    SliverToBoxAdapter head(String title, {bool action = false}) =>
        SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: _pageInset(context)),
            child: AppSectionHead(
              title,
              actionLabel: action ? l10n.discoverSeeAll : null,
              onAction: action
                  ? () => unawaited(const RunwaysRoute().push<void>(context))
                  : null,
            ),
          ),
        );

    if (!searching) {
      if (posts.isEmpty) return empty();
      return scroll(<Widget>[
        // The rail closes up when nothing is on (no live on this
        // deployment and no event ahead).
        if (rail.isNotEmpty) ...<Widget>[
          head(l10n.discoverRunwaysTitle, action: true),
          SliverToBoxAdapter(child: _Rail(cards: rail)),
        ],
        SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: _pageInset(context)),
            child: _EventsEntry(
              title: l10n.organiserEventsTitle,
              meta: l10n.organiserEventsEntryMeta,
              onPressed: () =>
                  unawaited(const EventsRoute().push<void>(context)),
            ),
          ),
        ),
        SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: _pageInset(context)),
            child: _EventsEntry(
              icon: LucideIcons.users,
              title: l10n.modelsTitle,
              meta: l10n.modelsRowMeta,
              onPressed: () =>
                  unawaited(const ModelsRoute().push<void>(context)),
            ),
          ),
        ),
        head(
          filters.fitsYou ? l10n.discoverLooksForYou : l10n.discoverLooksTitle,
        ),
        _grid(context, posts),
      ]);
    }

    final designers = explore.designers;
    switch (scope) {
      case _Scope.top:
        if (posts.isEmpty && designers.isEmpty) return empty();
        return scroll(<Widget>[
          if (designers.isNotEmpty) ...<Widget>[
            head(l10n.discoverDesignersTitle),
            _designerList(context, designers.take(3).toList()),
          ],
          if (posts.isNotEmpty) ...<Widget>[
            head(l10n.discoverLooksTitle),
            _grid(context, posts),
          ],
        ]);
      case _Scope.looks:
        if (posts.isEmpty) return empty();
        return scroll(<Widget>[
          head(l10n.discoverLooksTitle),
          _grid(context, posts),
        ]);
      case _Scope.designers:
        if (designers.isEmpty) return empty();
        return scroll(<Widget>[
          head(l10n.discoverDesignersTitle),
          _designerList(context, designers),
        ]);
      case _Scope.reels:
        final reels = ref.watch(discoverReelsProvider(query));
        return switch (reels) {
          AsyncValue(:final value?) when value.isEmpty => empty(),
          AsyncValue(:final value?) => scroll(<Widget>[
            head(l10n.discoverReelsTitle),
            _gridSides(
              context,
              SliverGrid(
                gridDelegate: photoGridDelegate(columns: _columnsOf(context)),
                delegate: SliverChildBuilderDelegate(
                  childCount: value.length,
                  (context, index) => ReelGridTile(
                    image: seedMediaImage(value[index].posterAsset),
                    semanticLabel: value[index].caption,
                    views: formatCount(value[index].views),
                    onPressed: () =>
                        unawaited(const ReelsRoute().push<void>(context)),
                  ),
                ),
              ),
            ),
          ]),
          AsyncError() => _Centered(
            child: StateMessage(
              kind: StateMessageKind.error,
              icon: LucideIcons.circleAlert,
              title: l10n.discoverErrorTitle,
              body: l10n.discoverErrorBody,
              actionLabel: l10n.discoverErrorAction,
              onAction: () => ref.invalidate(discoverReelsProvider),
            ),
          ),
          _ => const _DiscoverSkeleton(),
        };
      case _Scope.live:
        final needle = query.toLowerCase();
        final cards = <RunwayCard>[
          for (final card in rail)
            if (card.title.toLowerCase().contains(needle) ||
                card.host.toLowerCase().contains(needle) ||
                card.hostName.toLowerCase().contains(needle))
              card,
        ];
        if (cards.isEmpty) return empty();
        return scroll(<Widget>[
          head(l10n.discoverLiveTitle),
          SliverPadding(
            padding: EdgeInsets.symmetric(
              horizontal: AppSpaceTokens.s16 + _pageInset(context),
            ),
            sliver: SliverToBoxAdapter(
              child: Wrap(
                spacing: AppSpaceTokens.s8,
                runSpacing: AppSpaceTokens.s8,
                children: <Widget>[for (final c in cards) _RunwayTile(card: c)],
              ),
            ),
          ),
        ]);
    }
  }

  Widget _grid(BuildContext context, List<Post> posts) => _gridSides(
    context,
    SliverGrid(
      gridDelegate: photoGridDelegate(columns: _columnsOf(context)),
      delegate: SliverChildBuilderDelegate(
        childCount: posts.length,
        (context, index) => _GridTile(post: posts[index]),
      ),
    ),
  );

  /// The designers found: a list on a phone; on a medium or expanded window
  /// as many columns as the page takes at [_designerMinWidth], so each
  /// Follow stays beside its name.
  Widget _designerList(BuildContext context, List<DesignerSummary> designers) {
    if (context.windowClass.isCompact) {
      return SliverPadding(
        padding: EdgeInsets.symmetric(horizontal: _pageInset(context)),
        sliver: SliverList(
          delegate: SliverChildBuilderDelegate(
            childCount: designers.length,
            (context, index) => DesignerRow(designer: designers[index]),
          ),
        ),
      );
    }
    final inset = _pageInset(context);
    final content = MediaQuery.sizeOf(context).width - 2 * inset;
    // Larger text needs wider rows: the narrowest grows with it.
    final least = MediaQuery.textScalerOf(context).scale(_designerMinWidth);
    final columns =
        ((content + AppSpaceTokens.s8) / (least + AppSpaceTokens.s8))
            .floor()
            .clamp(1, 4);
    final cell = ((content - (columns - 1) * AppSpaceTokens.s8) / columns)
        .floorToDouble();
    return SliverPadding(
      padding: EdgeInsets.symmetric(horizontal: inset),
      sliver: SliverToBoxAdapter(
        child: Wrap(
          spacing: AppSpaceTokens.s8,
          children: <Widget>[
            for (final designer in designers)
              SizedBox(
                width: cell,
                child: DesignerRow(designer: designer),
              ),
          ],
        ),
      ),
    );
  }

  /// The narrowest a designer result gets on a medium or expanded window.
  static const double _designerMinWidth = 280;
}

/// The Runways and Events rail: 170 wide 3:4 tiles, 8 px apart, 16 px in.
class _Rail extends StatelessWidget {
  const _Rail({required this.cards});

  final List<RunwayCard> cards;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: LiveTile.heightFor(LiveTile.phoneWidth),
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: EdgeInsets.symmetric(
          horizontal: AppSpaceTokens.s16 + _pageInset(context),
        ),
        itemCount: cards.length,
        separatorBuilder: (_, _) => const SizedBox(width: AppSpaceTokens.s8),
        itemBuilder: (_, i) => _RunwayTile(card: cards[i]),
      ),
    );
  }
}

/// The Events entry under the Runways and Events rail: the way to the full
/// Events list.
class _EventsEntry extends StatelessWidget {
  const _EventsEntry({
    required this.title,
    required this.meta,
    required this.onPressed,
    this.icon = LucideIcons.calendar,
  });

  final IconData icon;
  final String title;
  final String meta;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final type = context.appType;
    return AppTapArea(
      onPressed: onPressed,
      radius: BorderRadius.circular(context.appRadii.md),
      semanticLabel: '$title. $meta',
      builder: (context, state) => Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpaceTokens.s16,
          vertical: AppSpaceTokens.s12,
        ),
        child: Row(
          spacing: AppSpaceTokens.s12,
          children: <Widget>[
            Icon(icon, size: 24, color: colors.textPrimary),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    title,
                    style: type.bodyStrong.copyWith(color: colors.textPrimary),
                  ),
                  Text(
                    meta,
                    style: type.caption.copyWith(color: colors.textSecondary),
                  ),
                ],
              ),
            ),
            Icon(
              LucideIcons.chevronRight,
              size: 20,
              color: colors.textSecondary,
            ),
          ],
        ),
      ),
    );
  }
}

class _RunwayTile extends StatelessWidget {
  const _RunwayTile({required this.card});

  final RunwayCard card;

  @override
  Widget build(BuildContext context) {
    return LiveTile(
      kind: switch (card.kind) {
        RunwayKind.live => LiveTileKind.live,
        RunwayKind.upcoming => LiveTileKind.upcoming,
        RunwayKind.replay => LiveTileKind.replay,
      },
      title: card.title,
      host: card.hostName,
      hostImage: seedMediaImageOrNull(card.hostAvatarAsset),
      image: seedMediaImageOrNull(card.posterAsset),
      meta: card.meta,
      onPressed: () => unawaited(
        (card.isEvent
                ? EventRoute(id: card.id)
                : card.kind == RunwayKind.replay
                ? PostDetailRoute(id: card.id)
                : LiveViewerRoute(id: card.id))
            .push<void>(context),
      ),
    );
  }
}

class _GridTile extends StatefulWidget {
  const _GridTile({required this.post});

  final Post post;

  @override
  State<_GridTile> createState() => _GridTileState();
}

class _GridTileState extends State<_GridTile> {
  /// Long-press peek (pages.md C3: "scale 0.97 + dim, MI haptic light"):
  /// held past the long-press timeout the tile scales and dims.
  bool _peeking = false;

  void _setPeek({required bool peeking}) {
    if (_peeking == peeking) return;
    setState(() => _peeking = peeking);
    if (peeking) AppHaptics.light();
  }

  @override
  Widget build(BuildContext context) {
    final post = widget.post;
    final colors = context.appColors;
    return GestureDetector(
      onLongPressStart: (_) => _setPeek(peeking: true),
      onLongPressEnd: (_) => _setPeek(peeking: false),
      onLongPressCancel: () => _setPeek(peeking: false),
      child: AnimatedScale(
        scale: _peeking ? 0.97 : 1,
        duration: const Duration(milliseconds: 120),
        child: Stack(
          fit: StackFit.expand,
          children: <Widget>[
            ReelGridTile(
              image: seedMediaImage(post.media.first.url),
              kind: ReelGridKind.post,
              semanticLabel: post.media.first.altText,
              onPressed: () =>
                  unawaited(PostDetailRoute(id: post.id).push<void>(context)),
            ),
            if (_peeking)
              IgnorePointer(
                child: ColoredBox(
                  color: colors.textPrimary.withValues(alpha: 0.25),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
