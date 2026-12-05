import 'dart:async' show unawaited;

import 'package:apparule/src/core/async/run_action.dart';
import 'package:apparule/src/core/data/persistence_service.dart';
import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_haptics.dart';
import 'package:apparule/src/core/ui/app_screen.dart';
import 'package:apparule/src/core/ui/chip.dart';
import 'package:apparule/src/core/ui/edge_resist_physics.dart';
import 'package:apparule/src/core/ui/empty_state.dart';
import 'package:apparule/src/core/ui/gradient_refresh_spinner.dart';
import 'package:apparule/src/core/ui/icon_button.dart';
import 'package:apparule/src/core/ui/pressable.dart';
import 'package:apparule/src/core/ui/skeleton.dart';
import 'package:apparule/src/core/ui/user_row.dart';
import 'package:apparule/src/core/utils/formats.dart';
import 'package:apparule/src/core/utils/seed_media.dart';
import 'package:apparule/src/features/feed/domain/designer_summary.dart';
import 'package:apparule/src/features/feed/domain/explore_results.dart';
import 'package:apparule/src/features/feed/domain/post.dart';
import 'package:apparule/src/features/feed/presentation/explore_view_model.dart';
import 'package:apparule/src/features/profile/presentation/follow_list_view_model.dart';
import 'package:apparule/src/features/profile/presentation/unfollow_confirm_sheet.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

/// The C3 tag chips — real style tags from the seeded narrative (the
/// canvas chips are placeholders; honest data wins, same rule as the
/// story rail).
const List<String> _tagChips = <String>[
  'ankara',
  'bridal',
  'traditional',
  'menswear',
];

/// Recent-searches cap — web `RECENT_MAX` parity.
const int _recentMax = 5;

/// C3 — explore/discover (pages.md: search + 3-col grid; search-results
/// state = B2's sectioned Designers-above-Outfits; "Near me" re-ranks,
/// never hard-filters). The search field grows the recent-searches
/// dropdown on focus (D36) and the grid pull-refreshes (MI-5, D25).
class ExploreScreen extends ConsumerStatefulWidget {
  const ExploreScreen({super.key});

  @override
  ConsumerState<ExploreScreen> createState() => _ExploreScreenState();
}

class _ExploreScreenState extends ConsumerState<ExploreScreen> {
  final TextEditingController _search = TextEditingController();
  final FocusNode _searchFocus = FocusNode();
  String _query = '';
  String? _tag;
  bool _nearMe = true;
  List<String> _recent = <String>[];

  @override
  void initState() {
    super.initState();
    // Focus + text drive the dropdown and the in-field clear affordance.
    _searchFocus.addListener(_onSearchChrome);
    _search.addListener(_onSearchChrome);
    unawaited(_loadRecent());
  }

  void _onSearchChrome() => setState(() {});

  Future<void> _loadRecent() async {
    // Best-effort local view preference (web localStorage parity) — a
    // storage failure just means an empty dropdown.
    try {
      final recent = await ref
          .read(persistenceServiceProvider)
          .readRecentSearches();
      if (mounted) setState(() => _recent = recent);
    } on Object {
      // Storage unavailable — the dropdown simply won't persist.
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
    setState(() => _query = query);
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
      // Storage unavailable — the dropdown simply won't persist.
    }
  }

  void _submitRecent(String term) {
    _search.text = term;
    _searchFocus.unfocus();
    _submit(term);
  }

  void _clear() {
    _search.clear();
    setState(() => _query = '');
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final radii = theme.extension<AppRadii>()!;
    final typography = theme.extension<AppTypography>()!;
    final state = ref.watch(
      exploreViewModelProvider(query: _query, tag: _tag, nearMe: _nearMe),
    );
    // Recent-searches dropdown on focus with an empty field (web
    // ExploreView `showRecent` parity).
    final showRecent =
        _searchFocus.hasFocus && _recent.isNotEmpty && _search.text.isEmpty;

    return Scaffold(
      backgroundColor: colors.bgGround,
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpaceTokens.s16,
                AppSpaceTokens.s12,
                AppSpaceTokens.s16,
                0,
              ),
              child: TextField(
                controller: _search,
                focusNode: _searchFocus,
                onSubmitted: _submit,
                textInputAction: TextInputAction.search,
                cursorColor: colors.accentDefault,
                style: typography.body.copyWith(color: colors.textPrimary),
                decoration: InputDecoration(
                  hintText: l10n.exploreSearchHint,
                  hintStyle: typography.body.copyWith(
                    color: colors.textSecondary,
                  ),
                  prefixIcon: Icon(
                    LucideIcons.search,
                    size: 20,
                    color: colors.textSecondary,
                  ),
                  // In-field clear (D36) — the empty-state CTA is no
                  // longer the only escape from a submitted query.
                  suffixIcon: _search.text.isEmpty
                      ? null
                      : AppIconButton(
                          icon: LucideIcons.x,
                          plain: true,
                          size: AppIconButtonSize.s,
                          semanticLabel: l10n.exploreClearSearch,
                          onPressed: _clear,
                        ),
                  isDense: true,
                  filled: true,
                  fillColor: colors.bgSurface,
                  contentPadding: const EdgeInsets.symmetric(
                    vertical: AppSpaceTokens.s12,
                  ),
                  border: _searchBorder(colors.lineHairline, radii.md),
                  enabledBorder: _searchBorder(colors.lineHairline, radii.md),
                  focusedBorder: _searchBorder(
                    colors.accentDefault,
                    radii.md,
                    width: 2,
                  ),
                ),
              ),
            ),
            if (showRecent)
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpaceTokens.s16,
                  AppSpaceTokens.s4,
                  AppSpaceTokens.s16,
                  0,
                ),
                child: Semantics(
                  container: true,
                  label: l10n.exploreRecentSearches,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: colors.bgSurface,
                      border: Border.all(color: colors.lineHairline),
                      borderRadius: BorderRadius.circular(radii.md),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        for (final term in _recent)
                          AppPressable(
                            onPressed: () => _submitRecent(term),
                            semanticLabel: term,
                            excludeSemantics: true,
                            builder: (context, state) => Stack(
                              clipBehavior: Clip.none,
                              children: <Widget>[
                                Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: AppSpaceTokens.s12,
                                    vertical: AppSpaceTokens.s10,
                                  ),
                                  child: Text(
                                    term,
                                    style: typography.body.copyWith(
                                      color: colors.textPrimary,
                                    ),
                                  ),
                                ),
                                ...appControlOverlays(
                                  context,
                                  state,
                                  radius: BorderRadius.circular(radii.md),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            SizedBox(
              height: 56,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpaceTokens.s16,
                  vertical: AppSpaceTokens.s14,
                ),
                children: <Widget>[
                  Padding(
                    padding: const EdgeInsets.only(right: AppSpaceTokens.s8),
                    child: AppChip(
                      label: l10n.exploreNearMe,
                      selected: _nearMe,
                      onPressed: () => setState(() => _nearMe = !_nearMe),
                    ),
                  ),
                  for (final tag in _tagChips)
                    Padding(
                      padding: const EdgeInsets.only(right: AppSpaceTokens.s8),
                      child: AppChip(
                        label: humanizeMeasureName(tag),
                        selected: _tag == tag,
                        onPressed: () =>
                            setState(() => _tag = _tag == tag ? null : tag),
                      ),
                    ),
                ],
              ),
            ),
            Expanded(
              // Value-preserving switch (CLASS 2): the MI-5 refresh and
              // the follow fan-out re-derive this family — the rendered
              // grid must survive the rebuild.
              child: switch (state) {
                AsyncValue(:final value?) => GradientRefreshSpinner(
                  // MI-5 pull-to-refresh (D25) — re-derives the family.
                  onRefresh: () => runAction(context, () {
                    ref.invalidate(exploreViewModelProvider);
                    return ref.read(
                      exploreViewModelProvider(
                        query: _query,
                        tag: _tag,
                        nearMe: _nearMe,
                      ).future,
                    );
                  }),
                  child: _ExploreResultsView(
                    results: value,
                    query: _query,
                    onClearSearch: _clear,
                  ),
                ),
                AsyncError() => AppLoadFailed(
                  message: l10n.screenLoadFailed,
                  retryLabel: l10n.screenRetry,
                  onRetry: () => ref.invalidate(exploreViewModelProvider),
                ),
                _ => const _ExploreSkeleton(),
              },
            ),
          ],
        ),
      ),
    );
  }
}

OutlineInputBorder _searchBorder(
  Color color,
  double radius, {
  double width = 1,
}) => OutlineInputBorder(
  borderRadius: BorderRadius.circular(radius),
  borderSide: BorderSide(color: color, width: width),
);

const SliverGridDelegateWithFixedCrossAxisCount _gridDelegate =
    SliverGridDelegateWithFixedCrossAxisCount(
      crossAxisCount: 3,
      mainAxisSpacing: AppSpaceTokens.s4,
      crossAxisSpacing: AppSpaceTokens.s4,
    );

/// The C3-explore-loading frame: a 3-col media-skeleton grid.
class _ExploreSkeleton extends StatelessWidget {
  const _ExploreSkeleton();

  @override
  Widget build(BuildContext context) {
    return GridView.builder(
      physics: const NeverScrollableScrollPhysics(),
      padding: const EdgeInsets.symmetric(horizontal: AppSpaceTokens.s16),
      gridDelegate: _gridDelegate,
      itemCount: 12,
      itemBuilder: (context, index) => const Skeleton(kind: SkeletonKind.media),
    );
  }
}

class _ExploreResultsView extends ConsumerWidget {
  const _ExploreResultsView({
    required this.results,
    required this.query,
    required this.onClearSearch,
  });

  final ExploreResults results;
  final String query;
  final VoidCallback onClearSearch;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final typography = theme.extension<AppTypography>()!;
    final searching = query.isNotEmpty;

    if (results.posts.isEmpty && results.designers.isEmpty) {
      return Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(AppSpaceTokens.s16),
          child: EmptyState(
            kind: EmptyStateKind.explore,
            line: searching
                ? l10n.exploreNoResults(query)
                : l10n.exploreNoFilterResults,
            onCta: onClearSearch,
          ),
        ),
      );
    }

    // Top-edge overscroll drives the MI-5 spinner on both platforms.
    const physics = EdgeResistPhysics(parent: AlwaysScrollableScrollPhysics());
    final grid = SliverPadding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpaceTokens.s16),
      sliver: SliverGrid(
        gridDelegate: _gridDelegate,
        delegate: SliverChildBuilderDelegate(
          childCount: results.posts.length,
          (context, index) => _GridTile(post: results.posts[index]),
        ),
      ),
    );

    if (!searching) {
      return CustomScrollView(physics: physics, slivers: <Widget>[grid]);
    }

    // Search-results state (pages.md B2 [Specified 2026-07-18]):
    // Designers (UserRow + MI-7 Follow) above the Outfits grid, with
    // per-section empty copy.
    final sectionHeader = typography.bodyStrong.copyWith(
      color: colors.textPrimary,
    );
    return CustomScrollView(
      physics: physics,
      slivers: <Widget>[
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(
            AppSpaceTokens.s16,
            AppSpaceTokens.s8,
            AppSpaceTokens.s16,
            AppSpaceTokens.s4,
          ),
          sliver: SliverToBoxAdapter(
            child: Text(l10n.exploreDesignersSection, style: sectionHeader),
          ),
        ),
        if (results.designers.isEmpty)
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(
              AppSpaceTokens.s16,
              AppSpaceTokens.s4,
              AppSpaceTokens.s16,
              AppSpaceTokens.s8,
            ),
            sliver: SliverToBoxAdapter(
              child: Text(
                l10n.exploreNoDesigners(query),
                style: typography.caption.copyWith(
                  color: colors.textSecondary,
                ),
              ),
            ),
          )
        else
          SliverList(
            delegate: SliverChildBuilderDelegate(
              childCount: results.designers.length,
              (context, index) =>
                  _DesignerRow(designer: results.designers[index]),
            ),
          ),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(
            AppSpaceTokens.s16,
            AppSpaceTokens.s16,
            AppSpaceTokens.s16,
            AppSpaceTokens.s8,
          ),
          sliver: SliverToBoxAdapter(
            child: Text(
              l10n.exploreOutfitsSection(results.posts.length),
              style: sectionHeader,
            ),
          ),
        ),
        grid,
      ],
    );
  }
}

class _DesignerRow extends ConsumerWidget {
  const _DesignerRow({required this.designer});

  final DesignerSummary designer;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // The canonical B2-parity search row is UserRow (design.md §8.2b):
    // the row body opens the C9 profile, the trailing button carries the
    // MI-7 morph — optimistic through FollowGraphController's overlay
    // (D02/D19: this frame, not after the round-trip), unfollow armed
    // behind the confirm sheet.
    final follows =
        ref.watch(followGraphControllerProvider)[designer.username] ??
        designer.viewerFollows;
    return UserRow(
      username: designer.username,
      meta: '${designer.displayName} · ${designer.locality}',
      image: seedMediaImageOrNull(designer.avatarUrl),
      verified: designer.verified,
      trailing: follows ? UserRowTrailing.following : UserRowTrailing.follow,
      onTap: () => PublicProfileRoute(
        username: designer.username,
      ).push<void>(context),
      onFollow: () => unawaited(
        runAction(
          context,
          () => ref
              .read(followGraphControllerProvider.notifier)
              .setFollow(designer.username, follow: true),
        ),
      ),
      onFollowingTap: () async {
        final confirmed = await showUnfollowConfirmSheet(
          context,
          username: designer.username,
          image: seedMediaImageOrNull(designer.avatarUrl),
        );
        if (confirmed && context.mounted) {
          await runAction(
            context,
            () => ref
                .read(followGraphControllerProvider.notifier)
                .setFollow(designer.username, follow: false),
          );
        }
      },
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
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final radii = theme.extension<AppRadii>()!;
    final radius = BorderRadius.circular(radii.md);
    return GestureDetector(
      onLongPressStart: (_) => _setPeek(peeking: true),
      onLongPressEnd: (_) => _setPeek(peeking: false),
      onLongPressCancel: () => _setPeek(peeking: false),
      child: AppPressable(
        onPressed: () => PostDetailRoute(id: post.id).push<void>(context),
        semanticLabel: post.media.first.altText,
        excludeSemantics: true,
        builder: (context, state) => AnimatedScale(
          scale: state.pressed || _peeking ? 0.97 : 1,
          duration: const Duration(milliseconds: 120),
          child: Stack(
            clipBehavior: Clip.none,
            fit: StackFit.expand,
            children: <Widget>[
              ClipRRect(
                borderRadius: radius,
                child: ColoredBox(
                  color: colors.bgRaised,
                  child: Image(
                    image: seedMediaImage(post.media.first.url),
                    fit: BoxFit.cover,
                  ),
                ),
              ),
              if (state.pressed || _peeking)
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: colors.textPrimary.withValues(alpha: 0.25),
                    borderRadius: radius,
                  ),
                ),
              ...appControlOverlays(context, state, radius: radius),
            ],
          ),
        ),
      ),
    );
  }
}
