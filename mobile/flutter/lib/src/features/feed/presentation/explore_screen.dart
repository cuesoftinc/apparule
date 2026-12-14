import 'dart:async' show Timer, unawaited;

import 'package:apparule/src/core/async/run_action.dart';
import 'package:apparule/src/core/data/persistence_service.dart';
import 'package:apparule/src/core/data/reference_repository.dart';
import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/paging/app_refresh_scroll_view.dart';
import 'package:apparule/src/core/paging/paged_notifier.dart';
import 'package:apparule/src/core/paging/paged_state.dart';
import 'package:apparule/src/core/paging/paged_views.dart' show PagedFooter;
import 'package:apparule/src/core/theme/tokens/layout_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/core/ui/app_haptics.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/bar_scroll.dart';
import 'package:apparule/src/core/ui/chip_row.dart';
import 'package:apparule/src/core/ui/flat_list.dart';
import 'package:apparule/src/core/ui/live_tile.dart';
import 'package:apparule/src/core/ui/person_row_skeleton.dart';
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
import 'package:apparule/src/features/feed/data/deleted_posts.dart';
import 'package:apparule/src/features/feed/domain/designer_summary.dart';
import 'package:apparule/src/features/feed/domain/post.dart';
import 'package:apparule/src/features/feed/presentation/designer_row.dart';
import 'package:apparule/src/features/feed/presentation/explore_filter_sheet.dart';
import 'package:apparule/src/features/feed/presentation/explore_filters.dart';
import 'package:apparule/src/features/feed/presentation/explore_view_model.dart';
import 'package:apparule/src/features/feed/presentation/feed_page_layout.dart';
import 'package:apparule/src/features/feed/presentation/home_side_column.dart'
    show suggestedDesignersProvider;
import 'package:apparule/src/features/feed/presentation/not_interested.dart';
import 'package:apparule/src/features/live_events/presentation/runway_rail.dart';
import 'package:apparule/src/features/reels/data/reel_repository.dart';
import 'package:apparule/src/features/reels/domain/reel.dart';
import 'package:apparule/src/features/safety/data/blocked_authors.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:apparule/src/routing/share_link_routes.dart' show reelLocation;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// Recent-searches cap — web `RECENT_MAX` parity.
const int _recentMax = 5;

/// The result tabs a search shows, in the Figma Chip Row order.
enum _Scope { top, looks, designers, reels, live }

/// The Reels a search matches, a page at a time: the For You Reels, those
/// whose caption or designer match; a page with no match reads on to the
/// next, so a short result never stops the list before its end.
// The family provider type has no public name.
// ignore: specify_nonobvious_property_types
final discoverReelsProvider = AsyncNotifierProvider.autoDispose
    .family<DiscoverReelsNotifier, PagedState<Reel>, String>(
      DiscoverReelsNotifier.new,
    );

class DiscoverReelsNotifier extends PagedNotifier<Reel> {
  DiscoverReelsNotifier(this.query);

  final String query;

  @override
  Future<PagedPage<Reel>> fetchPage(String? cursor) async {
    final needle = query.trim().toLowerCase();
    final repository = ref.read(reelRepositoryProvider);
    var next = cursor;
    while (true) {
      final page = await repository.reelsPage(cursor: next);
      final matches = <Reel>[
        for (final reel in page.items)
          if (reel.caption.toLowerCase().contains(needle) ||
              reel.designer.toLowerCase().contains(needle) ||
              reel.displayName.toLowerCase().contains(needle))
            reel,
      ];
      if (matches.isNotEmpty || page.nextCursor == null) {
        return PagedPage<Reel>(matches, page.nextCursor);
      }
      next = page.nextCursor;
    }
  }

  @override
  Object keyOf(Reel item) => item.id;
}

/// Discover: the Figma `Discover` frames. The search field, the category
/// chips, the Runways and Events rail over the Looks grid, and the search
/// results (designers and looks) with their empty, loading and error states.
/// The search field grows the recent-searches list on focus (D36) and the
/// scroller pull-refreshes (MI-5, D25) and pages: the next page of looks
/// (or designers, or Reels) opens one screen before the end.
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
    _debounce?.cancel();
    _search.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  void _submit(String value) {
    _debounce?.cancel();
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

  /// How long typing pauses before the results follow it.
  static const Duration searchDebounce = Duration(milliseconds: 350);

  Timer? _debounce;

  /// Results follow the typing after a short pause (Instagram's search as you
  /// type); an emptied field or its clear control returns to Discover at once.
  /// Only a submit adds the term to the recent searches.
  void _onSearchChanged(String text) {
    _debounce?.cancel();
    final term = text.trim();
    if (term.isEmpty) {
      if (_query.isNotEmpty) {
        setState(() {
          _query = '';
          _scope = _Scope.top;
        });
      }
      return;
    }
    if (term == _query) return;
    _debounce = Timer(searchDebounce, () {
      if (!mounted) return;
      setState(() {
        _query = term;
        _scope = _Scope.top;
      });
    });
  }

  void _clearFilters() {
    _debounce?.cancel();
    _search.clear();
    setState(() {
      _query = '';
      _scope = _Scope.top;
      _filters = const ExploreFilters();
    });
  }

  Future<void> _openFilters() async {
    final posts = ref.read(exploreViewModelProvider(_args)).value?.items;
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

  ExploreArgs get _args => ExploreArgs(
    query: _query,
    category: _filters.categoryFor(searching: _query.isNotEmpty),
    nearMe: _filters.fitsYou,
  );

  void _retry() {
    ref
      ..invalidate(exploreViewModelProvider)
      ..invalidate(exploreDesignersProvider)
      ..invalidate(runwayRailProvider)
      ..invalidate(discoverReelsProvider);
  }

  /// Pull to refresh: the lists on screen read their first page again and
  /// the Runways rail reads again.
  Future<void> _refresh() => runAction(context, () async {
    final searching = _query.isNotEmpty;
    await Future.wait<void>(<Future<void>>[
      ref.read(exploreViewModelProvider(_args).notifier).refresh(),
      if (searching)
        ref.read(exploreDesignersProvider(_query).notifier).refresh(),
      if (searching && _scope == _Scope.reels)
        ref.read(discoverReelsProvider(_query).notifier).refresh(),
      ref.refresh(runwayRailProvider.future),
    ]);
  });

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.appColors;
    final type = context.appType;
    final searching = _query.isNotEmpty;
    final rail = ref.watch(runwayRailProvider);
    final deleted = ref.watch(deletedPostsProvider);
    final explore = withoutNotInterestedValue<PagedState<Post>>(
      withoutBlocked<PagedState<Post>>(
        ref.watch(exploreViewModelProvider(_args)),
        ref.watch(blockedAuthorsProvider),
        (state, blocked) => state.copyWith(
          items: <Post>[
            for (final p in state.items)
              if (!blocked(p.designer.username) && !deleted.contains(p.id)) p,
          ],
        ),
      ),
      ref.watch(notInterestedPostsProvider),
      (state, hidden) => state.copyWith(
        items: withoutNotInterested<Post>(state.items, hidden, (p) => p.id),
      ),
    );
    final designers = searching
        ? withoutBlocked<PagedState<DesignerSummary>>(
            ref.watch(exploreDesignersProvider(_query)),
            ref.watch(blockedAuthorsProvider),
            (state, blocked) => state.copyWith(
              items: <DesignerSummary>[
                for (final d in state.items)
                  if (!blocked(d.username)) d,
              ],
            ),
          )
        : const AsyncData<PagedState<DesignerSummary>>(
            PagedState<DesignerSummary>(),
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
        (designers.hasError && !designers.isLoading) ||
        (rail.hasError && !rail.isLoading);
    final Widget body;
    if (failed) {
      body = _Centered(
        lift: framed ? _errorLift : 0,
        child: StateMessage(
          kind: StateMessageKind.error,
          icon: AppIcons.alertCircle,
          title: l10n.discoverErrorTitle,
          body: l10n.discoverErrorBody,
          actionLabel: l10n.discoverErrorAction,
          onAction: _retry,
        ),
      );
    } else if (!explore.hasValue || !designers.hasValue || !rail.hasValue) {
      body = const _DiscoverSkeleton();
    } else {
      body = _Results(
        args: _args,
        posts: explore.requireValue,
        designers: designers.requireValue,
        rail: rail.requireValue,
        query: _query,
        filters: _filters,
        scope: scope,
        onClear: _clearFilters,
        onRefresh: _refresh,
      );
    }

    return Scaffold(
      backgroundColor: colors.bgSurface,
      body: SafeArea(
        bottom: false,
        child: TopBarHost(
          ground: colors.bgSurface,
          hides: !framed,
          body: body,
          bar: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Padding(
                padding: EdgeInsets.fromLTRB(
                  AppLayoutTokens.pageMargin + inset,
                  AppSpaceTokens.s8,
                  AppLayoutTokens.pageMargin + inset,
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
                    AppLayoutTokens.pageMargin + inset,
                    AppSpaceTokens.s4,
                    AppLayoutTokens.pageMargin + inset,
                    0,
                  ),
                  child: Semantics(
                    container: true,
                    label: l10n.exploreRecentSearches,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: colors.bgSurface,
                        border: Border.all(color: colors.lineHairline),
                        borderRadius: BorderRadius.circular(
                          context.appRadii.md,
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: <Widget>[
                          for (final term in _recent)
                            AppTapArea(
                              onPressed: () => _submitRecent(term),
                              radius: BorderRadius.circular(
                                context.appRadii.md,
                              ),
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
            ],
          ),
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
    padding: EdgeInsets.only(
      top: MediaQuery.paddingOf(context).top,
      bottom: AppSpaceTokens.s2 * lift + tabBarClearance(context),
    ),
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
          padding: EdgeInsets.only(
            top: AppSpaceTokens.s8 + MediaQuery.paddingOf(context).top,
            bottom: AppSpaceTokens.s16,
          ),
          sliver: SliverToBoxAdapter(
            child: SizedBox(
              height: LiveTile.heightFor(LiveTile.phoneWidth),
              child: ListView(
                scrollDirection: Axis.horizontal,
                physics: const NeverScrollableScrollPhysics(),
                padding: EdgeInsets.symmetric(
                  horizontal: AppLayoutTokens.pageMargin + inset,
                ),
                children: <Widget>[
                  for (var i = 0; i < (inset > 0 ? AppSpaceTokens.s6 : 3); i++)
                    const Padding(
                      padding: EdgeInsetsDirectional.only(
                        end: AppSpaceTokens.s8,
                      ),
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

/// Fewer tiles than this on screen keep asking for pages: a filter that cuts
/// a page down must not leave the list short of a screen.
const int _fillTiles = 12;

bool _asks<T>(PagedState<T> state) =>
    state.hasMore && !state.loadingMore && state.loadMoreError == null;

class _Results extends ConsumerWidget {
  const _Results({
    required this.args,
    required this.posts,
    required this.designers,
    required this.rail,
    required this.query,
    required this.filters,
    required this.scope,
    required this.onClear,
    required this.onRefresh,
  });

  final ExploreArgs args;
  final PagedState<Post> posts;
  final PagedState<DesignerSummary> designers;
  final List<RunwayCard> rail;
  final String query;
  final ExploreFilters filters;
  final _Scope scope;
  final VoidCallback onClear;
  final Future<void> Function() onRefresh;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final searching = query.isNotEmpty;
    final shown = filters.apply(
      posts.items,
      rates: ref.watch(fxRatesProvider).value,
    );
    final postsList = ref.read(exploreViewModelProvider(args).notifier);
    final designersList = searching
        ? ref.read(exploreDesignersProvider(query).notifier)
        : null;

    // Top-edge overscroll drives the platform's pull to refresh; the next
    // page is asked for one screen before the end.
    Widget scroll(List<Widget> slivers, {VoidCallback? onNearEnd}) =>
        AppRefreshScrollView(
          padding: EdgeInsets.only(top: MediaQuery.paddingOf(context).top),
          onRefresh: onRefresh,
          onNearEnd: onNearEnd,
          slivers: slivers,
        );

    /// A page of looks that a filter cut to nothing reads on until one shows.
    void fill(PagedState<Object?> state, int visible, VoidCallback ask) {
      if (visible >= _fillTiles || !_asks(state)) return;
      WidgetsBinding.instance.addPostFrameCallback((_) => ask());
    }

    Widget empty() => _Centered(
      child: StateMessage(
        kind: StateMessageKind.empty,
        icon: AppIcons.search,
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

    /// The looks grid and the foot of its paging.
    List<Widget> looks() => <Widget>[
      _grid(context, shown),
      _gridSides(
        context,
        PagedFooter<Post>(
          state: posts,
          onRetry: () => unawaited(postsList.retry()),
          skeleton: const Skeleton(kind: SkeletonKind.tile),
          gridDelegate: photoGridDelegate(columns: _columnsOf(context)),
          skeletonCount: _columnsOf(context),
        ),
      ),
    ];
    void askLooks() => unawaited(postsList.loadMore());

    if (!searching) {
      fill(posts, shown.length, askLooks);
      if (shown.isEmpty && !posts.hasMore) return empty();
      // A narrowed grid is the page: the filtered looks sit right under the
      // chips, not under the browse sections they do not filter.
      if (filters.narrowed) {
        return scroll(<Widget>[
          head(l10n.discoverLooksTitle),
          ...looks(),
        ], onNearEnd: _asks(posts) ? askLooks : null);
      }
      final near = ref.watch(suggestedDesignersProvider).value;
      final nearYou = near == null || near.isEmpty
          ? const <Widget>[]
          : <Widget>[
              head(l10n.discoverNearYouTitle),
              _designerList(context, near.take(4).toList()),
            ];
      return scroll(<Widget>[
        // The rail closes up when nothing is on (no live on this
        // deployment and no event ahead).
        if (rail.isNotEmpty) ...<Widget>[
          head(l10n.discoverRunwaysTitle, action: true),
          SliverToBoxAdapter(child: _Rail(cards: rail)),
        ],
        SliverToBoxAdapter(
          child: AppFlatRow(
            icon: AppIcons.calendar,
            title: l10n.discoverEventsRow,
            detail: l10n.discoverEventsMeta,
            onPressed: () => unawaited(const EventsRoute().push<void>(context)),
          ),
        ),
        SliverToBoxAdapter(
          child: AppFlatRow(
            icon: AppIcons.calendarDays,
            title: l10n.discoverFashionWeeksRow,
            detail: l10n.discoverFashionWeeksMeta,
            onPressed: () =>
                unawaited(const FashionWeeksRoute().push<void>(context)),
          ),
        ),
        ...nearYou,
        head(
          filters.fitsYou ? l10n.discoverLooksForYou : l10n.discoverLooksTitle,
        ),
        ...looks(),
      ], onNearEnd: _asks(posts) ? askLooks : null);
    }

    switch (scope) {
      case _Scope.top:
        fill(posts, shown.length, askLooks);
        if (shown.isEmpty &&
            designers.items.isEmpty &&
            !posts.hasMore &&
            !designers.hasMore) {
          return empty();
        }
        return scroll(<Widget>[
          if (designers.items.isNotEmpty) ...<Widget>[
            head(l10n.discoverDesignersTitle),
            _designerList(context, designers.items.take(3).toList()),
          ],
          if (shown.isNotEmpty || posts.hasMore) ...<Widget>[
            head(l10n.discoverLooksTitle),
            ...looks(),
          ],
        ], onNearEnd: _asks(posts) ? askLooks : null);
      case _Scope.looks:
        fill(posts, shown.length, askLooks);
        if (shown.isEmpty && !posts.hasMore) return empty();
        return scroll(<Widget>[
          head(l10n.discoverLooksTitle),
          ...looks(),
        ], onNearEnd: _asks(posts) ? askLooks : null);
      case _Scope.designers:
        if (designers.items.isEmpty && !designers.hasMore) return empty();
        return scroll(
          <Widget>[
            head(l10n.discoverDesignersTitle),
            _designerList(context, designers.items),
            PagedFooter<DesignerSummary>(
              state: designers,
              onRetry: () => unawaited(designersList!.retry()),
              skeleton: _designerSkeletons(context),
            ),
          ],
          onNearEnd: _asks(designers)
              ? () => unawaited(designersList!.loadMore())
              : null,
        );
      case _Scope.reels:
        final reelsList = ref.read(discoverReelsProvider(query).notifier);
        final reels = ref.watch(discoverReelsProvider(query));
        return switch (reels) {
          AsyncValue(:final value?)
              when value.items.isEmpty && !value.hasMore =>
            empty(),
          AsyncValue(:final value?) => scroll(
            <Widget>[
              head(l10n.discoverReelsTitle),
              _gridSides(
                context,
                SliverGrid(
                  gridDelegate: photoGridDelegate(columns: _columnsOf(context)),
                  delegate: SliverChildBuilderDelegate(
                    childCount: value.items.length,
                    (context, index) => ReelGridTile(
                      image: seedMediaImage(
                        value.items[index].posterAsset,
                        width: ImageWidth.tile,
                      ),
                      semanticLabel: value.items[index].caption,
                      views: formatCount(value.items[index].views),
                      onPressed: () => unawaited(
                        context.push<void>(reelLocation(value.items[index].id)),
                      ),
                    ),
                  ),
                ),
              ),
              _gridSides(
                context,
                PagedFooter<Reel>(
                  state: value,
                  onRetry: () => unawaited(reelsList.retry()),
                  skeleton: const Skeleton(kind: SkeletonKind.tile),
                  gridDelegate: photoGridDelegate(columns: _columnsOf(context)),
                  skeletonCount: _columnsOf(context),
                ),
              ),
            ],
            onNearEnd: _asks(value)
                ? () => unawaited(reelsList.loadMore())
                : null,
          ),
          AsyncError() => _Centered(
            child: StateMessage(
              kind: StateMessageKind.error,
              icon: AppIcons.alertCircle,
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
              horizontal: AppLayoutTokens.pageMargin + _pageInset(context),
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
    final (:columns, :cell) = _designerColumns(context);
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

  /// The columns of designer results on a medium or expanded window and the
  /// width of one.
  ({int columns, double cell}) _designerColumns(BuildContext context) {
    final content = MediaQuery.sizeOf(context).width - 2 * _pageInset(context);
    // Larger text needs wider rows: the narrowest grows with it.
    final least = MediaQuery.textScalerOf(context).scale(_designerMinWidth);
    final columns =
        ((content + AppSpaceTokens.s8) / (least + AppSpaceTokens.s8))
            .floor()
            .clamp(1, 4);
    final cell = ((content - (columns - 1) * AppSpaceTokens.s8) / columns)
        .floorToDouble();
    return (columns: columns, cell: cell);
  }

  /// The designer rows loading under the list, in its own columns.
  Widget _designerSkeletons(BuildContext context) {
    if (context.windowClass.isCompact) {
      return Padding(
        padding: EdgeInsets.symmetric(horizontal: _pageInset(context)),
        child: const PersonRowSkeleton(),
      );
    }
    final (:columns, :cell) = _designerColumns(context);
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: _pageInset(context)),
      child: Wrap(
        spacing: AppSpaceTokens.s8,
        children: <Widget>[
          for (var i = 0; i < columns; i++)
            SizedBox(width: cell, child: const PersonRowSkeleton()),
        ],
      ),
    );
  }

  /// The narrowest a designer result gets on a medium or expanded window.
  static const double _designerMinWidth = 280;
}

/// The Runways and Events rail: 170 wide 3:4 tiles, 12 px apart, 20 px in.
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
          horizontal: AppLayoutTokens.pageMargin + _pageInset(context),
        ),
        itemCount: cards.length,
        separatorBuilder: (_, _) => const SizedBox(width: AppSpaceTokens.s12),
        itemBuilder: (_, i) => _RunwayTile(card: cards[i]),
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
      hostImage: seedMediaImageOrNull(
        card.hostAvatarAsset,
        width: ImageWidth.avatar,
      ),
      image: seedMediaImageOrNull(card.posterAsset, width: ImageWidth.tile),
      meta: card.meta,
      onPressed: () => unawaited(
        (card.isEvent ? EventRoute(id: card.id) : LiveViewerRoute(id: card.id))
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
              image: seedMediaImage(
                post.media.first.url,
                width: ImageWidth.tile,
                rungs: post.media.first.rungs,
              ),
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
