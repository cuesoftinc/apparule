"use client";

// B2 — Discover (Figma "Discover" frames, 1440 / 1024 / 390): the search
// field with Recent Searches, the chip row (Fits You, All, categories, the
// city chip that becomes Near Me), Runways and Events, the Looks grid (hover
// shows likes and comments), the Filters card (D93), sectioned search
// results (Designers above Looks), loading and offline states, and the post
// dialog. Render-only over useExplore and useLiveBoard.
import { ButtonLink } from "@/components/ui/Button";
import { Pressable } from "@/components/ui/Pressable";
import { useMemo, useState, type CSSProperties } from "react";
import Link from "next/link";
import { useRouter } from "next/navigation";
import { ChevronRight } from "@/components/icons";
import type { Post, Reel } from "@/models";
import { useAuth } from "@/auth/AuthContext";
import { useExplore } from "@/controllers/use-explore";
import { useLiveBoard, type LiveTileItem } from "@/controllers/use-live-board";
import { useDiscoverReels } from "@/controllers/use-discover-reels";
import { useCapability } from "@/controllers/use-capabilities";
import {
  scopesFor,
  SCOPE_LABEL,
  tileMatches,
  type DiscoverScope,
} from "@/lib/discover-scopes";
import { useFxRates } from "@/controllers/use-fx-rates";
import { useViewerCurrency } from "@/controllers/use-viewer-currency";
import {
  bandCurrencyFor,
  priceCurrencies,
  chipLabel,
  chipSelection,
  CHIP_LABELS,
  CHIP_ORDER,
  DEFAULT_FILTERS,
  sheetActive,
  tapChip,
} from "@/lib/discover-filters";
import { formatEventStart } from "@/lib/format";
import { Chip } from "@/components/ui/Chip";
import { EmptyState } from "@/components/ui/EmptyState";
import { ErrorState } from "@/components/ui/ErrorState";
import { GridTile, PICTURE_GRID } from "@/components/ui/GridTile";
import { LiveTile } from "@/components/ui/LiveTile";
import { PagedFooter } from "@/components/ui/PagedFooter";
import type { MorePagesView } from "@/controllers/use-more-pages";
import { Skeleton } from "@/components/ui/Skeleton";
import { UserRow } from "@/components/ui/UserRow";
import { PostDialog } from "../post/PostDialog";
import { PostOptionsSheet } from "../feed/PostOptionsSheet";
import { RequestStepperSheet } from "../feed/RequestStepperSheet";
import {
  UnfollowConfirmSheet,
  type UnfollowTarget,
} from "../UnfollowConfirmSheet";
import { useToasts } from "../toast-context";
import { DiscoverFiltersDialog } from "./DiscoverFiltersDialog";
import { DiscoverSearch } from "./DiscoverSearch";
import {
  AppPage,
  PageBody,
  PageHeader,
  PageState,
  PageToolbar,
} from "../page-scaffold";
import { useT } from "@/i18n/I18nProvider";
import { tNow } from "@/i18n/marker";

/** Side padding of a section in the body: 16 on a phone, 32 from 744 to 1023 (the page bleeds), none from 1024. */
const PAD = "px-page md:max-lg:px-8 lg:px-0";
/** The toolbar rows: the toolbar keeps its own gutter from 744. */
const TOOLBAR_PAD = "px-page md:px-0";
const GRID = `${PICTURE_GRID} grid-cols-3 md:grid-cols-4`;
const DESIGNERS_SHOWN = 3;
/** Fewer looks than the widest grid has columns. */
const SHORT_SET = 4;

/** Whole rows of the looks grid at 3 and at 4 columns: the grid's own list and tile shape. */
const SKELETON_TILES = 12;

function LooksSkeleton({
  testId,
  className,
}: {
  testId?: string;
  className?: string;
}) {
  return (
    <ul
      aria-busy="true"
      className={`${GRID} ${className ?? ""}`.trim()}
      data-testid={testId}
    >
      {Array.from({ length: SKELETON_TILES }, (_, i) => (
        <li key={i}>
          <GridTile skeleton />
        </li>
      ))}
    </ul>
  );
}

function ModelsLink() {
  const t = useT();
  return (
    <ButtonLink
      kind="ghost"
      size="md"
      href="/dashboard/models"
      data-testid="models-link"
      className="gap-1 focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-accent"
    >
      {t("Models")}
      <ChevronRight size={16} aria-hidden />
    </ButtonLink>
  );
}

function SectionHead({
  title,
  seeAll,
}: {
  title: string;
  seeAll?: { label?: string; href?: string; onClick?: () => void };
}) {
  const t = useT();
  // From 744 the link's padding bleeds, so it ends on the content edge.
  const link =
    "flex h-9 cursor-pointer items-center gap-0.5 rounded-pill px-2 md:-me-2 text-micro font-medium text-text-2 transition-colors duration-120 ease-standard hover:bg-hover hover:text-text active:bg-pressed motion-reduce:transition-none";
  return (
    <div
      className={`flex h-12 items-center justify-between md:mt-4 md:h-auto md:min-h-10 md:pb-2 ${PAD}`}
    >
      <h2 className="font-sans text-body font-semibold text-text md:font-display md:text-title">
        {title}
      </h2>
      {seeAll?.href ? (
        <Link href={seeAll.href} className={link}>
          {seeAll.label ?? t("See All")}
          <ChevronRight size={16} aria-hidden />
        </Link>
      ) : seeAll?.onClick ? (
        <Pressable type="button" onClick={seeAll.onClick} className={link}>
          {seeAll.label ?? t("See All")}
          <ChevronRight size={16} aria-hidden />
        </Pressable>
      ) : null}
    </div>
  );
}

// Under 744 Discover keeps its phone states where the phone design draws
// them: the error centred in a 60vh box under the search, an empty state in
// the flow under the Looks heading. From 744 the scaffold's PageState rules.
const PHONE_ERROR = "max-md:min-h-[60vh] max-md:flex-none max-md:py-0";
const PHONE_EMPTY = "max-md:flex-none max-md:justify-start max-md:py-0";

/** Discover Reels scope: Reels matching the search, in the one 3:4 tile. */
function ReelResults({
  loading,
  error,
  reels,
  query,
  onRetry,
  onOpen,
  onClear,
  more,
}: {
  loading: boolean;
  error: boolean;
  reels: Reel[];
  query: string;
  onRetry: () => void;
  onOpen: (id: string) => void;
  onClear: () => void;
  more?: MorePagesView;
}) {
  const t = useT();
  if (error) {
    return (
      <PageState className={PHONE_ERROR}>
        <ErrorState
          master
          title={t("Couldn't load Discover")}
          body={t("Check your connection and try again.")}
          onRetry={onRetry}
        />
      </PageState>
    );
  }
  if (loading) return <LooksSkeleton testId="reels-loading" />;
  if (reels.length === 0 && !more?.hasMore) {
    return (
      <PageState className={PHONE_EMPTY}>
        <EmptyState
          context="explore"
          title={t("No results found")}
          line={t("Try a different word, or clear a filter.")}
          ctaLabel={t("Clear Search")}
          onCta={onClear}
        />
      </PageState>
    );
  }
  return (
    <>
      <SectionHead title={t("Reels")} />
      <ul className={GRID} data-testid="reel-results" data-query={query}>
        {reels.map((reel) => (
          <li key={reel.id}>
            <GridTile
              src={reel.playback.poster_url ?? ""}
              alt={reel.caption ?? reel.designer.display_name}
              views={reel.view_count}
              onClick={() => onOpen(reel.id)}
            />
          </li>
        ))}
      </ul>
      {more ? (
        <PagedFooter
          hasMore={more.hasMore}
          loading={more.loadingMore}
          failed={more.loadMoreFailed}
          onLoadMore={more.loadMore}
          count={reels.length}
          testId="reel-results-footer"
        />
      ) : null}
    </>
  );
}

/** Discover Live scope: runways and events matching the search. */
function LiveResults({
  loading,
  tiles,
  query,
  onClear,
}: {
  loading: boolean;
  tiles: LiveTileItem[];
  query: string;
  onClear: () => void;
}) {
  const t = useT();
  if (loading) return <LooksSkeleton testId="live-loading" />;
  if (tiles.length === 0) {
    return (
      <PageState className={PHONE_EMPTY}>
        <EmptyState
          context="explore"
          title={t("No results found")}
          line={t("Try a different word, or clear a filter.")}
          ctaLabel={t("Clear Search")}
          onCta={onClear}
        />
      </PageState>
    );
  }
  return (
    <>
      <SectionHead title={t("Runways and Events")} />
      <ul
        className={`flex flex-wrap gap-2 ${PAD}`}
        data-testid="live-results"
        data-query={query}
      >
        {tiles.map((tile) =>
          tile.kind === "replay" ? (
            <li key={tile.reel.id}>
              <LiveTile
                kind="replay"
                coverUrl={tile.reel.playback.poster_url}
                hostName={tile.reel.designer.display_name}
                hostAvatarUrl={tile.reel.designer.avatar_url}
                title={tile.reel.caption ?? ""}
                viewers={tile.reel.view_count}
                href="/dashboard/reels"
              />
            </li>
          ) : (
            <li key={tile.stream.id}>
              <LiveTile
                kind={tile.kind}
                coverUrl={tile.stream.cover_url}
                hostName={tile.stream.host.display_name}
                hostAvatarUrl={tile.stream.host.avatar_url}
                title={tile.stream.title}
                viewers={tile.stream.viewers}
                startsLabel={
                  tile.stream.scheduled_at
                    ? formatEventStart(tile.stream.scheduled_at)
                    : undefined
                }
                href={`/dashboard/live/${tile.stream.id}`}
              />
            </li>
          ),
        )}
      </ul>
    </>
  );
}

export function ExploreView() {
  const t = useT();
  const router = useRouter();
  const explore = useExplore();
  const live = useLiveBoard();
  const { account } = useAuth();
  const { showToast } = useToasts();
  const [openPostId, setOpenPostId] = useState<string | null>(null);
  const [requestPost, setRequestPost] = useState<Post | null>(null);
  const [optionsPost, setOptionsPost] = useState<Post | null>(null);
  const [filtersOpen, setFiltersOpen] = useState(false);
  const [allDesigners, setAllDesigners] = useState(false);
  const [pickedScope, setPickedScope] = useState<DiscoverScope>("top");
  const [unfollowTarget, setUnfollowTarget] = useState<UnfollowTarget | null>(
    null,
  );

  const viewerCity = account?.profile_location?.city || null;
  const viewerCurrency = useViewerCurrency();
  const rates = useFxRates();
  const bandCurrency = bandCurrencyFor(viewerCurrency, rates);
  const lit = chipSelection(explore.filters);
  const searching = explore.submitted !== null;
  const reelsOn = useCapability("reels");
  const liveOn = useCapability("live");
  const scopes = scopesFor({ reels: reelsOn, live: liveOn });
  const scope: DiscoverScope =
    searching && scopes.includes(pickedScope) ? pickedScope : "top";
  const reelResults = useDiscoverReels(
    explore.submitted ?? "",
    searching && scope === "reels",
  );
  const { loadMore, caughtUp, loading } = explore;

  // Cities of the designers in the loaded results (the Filters City chips).
  const cities = useMemo(() => {
    const counts = new Map<string, number>();
    for (const post of explore.posts) {
      const city = post.designer.city;
      if (city) counts.set(city, (counts.get(city) ?? 0) + 1);
    }
    return [...counts.entries()]
      .sort((a, b) => b[1] - a[1] || a[0].localeCompare(b[0]))
      .map(([city]) => city);
  }, [explore.posts]);

  const tiles = live.tiles;
  const offline = typeof navigator !== "undefined" && !navigator.onLine;
  const failed = explore.error !== null && !loading;

  const { category } = explore.filters;
  const looksTitle = searching
    ? tNow("Looks")
    : explore.filters.nearMe
      ? viewerCity
        ? tNow("Looks Near You · {viewerCity}", { viewerCity: viewerCity })
        : tNow("Looks Near You")
      : category
        ? t(CHIP_LABELS[category])
        : lit.has("all")
          ? t("All Looks")
          : t("Looks for You");
  // A few looks sit in the middle of the grid's width, never in its left corner.
  const shortSet = explore.caughtUp && explore.posts.length < SHORT_SET;
  const noLooks = searching && !loading && explore.posts.length === 0;

  const designers =
    allDesigners || scope === "designers"
      ? explore.designers
      : explore.designers.slice(0, DESIGNERS_SHOWN);
  const liveResults = tiles.filter((tile) =>
    tileMatches(tile, explore.submitted ?? ""),
  );

  const grid = (
    <ul
      className={shortSet ? "flex flex-wrap justify-center gap-0.5" : GRID}
      data-testid="looks-grid"
    >
      {explore.posts.map((post) => (
        <li
          key={post.id}
          className={
            shortSet
              ? // under 1024 the few looks share the whole width (one tile at half), centred
                "w-[calc((100%-2px*(var(--short-n)-1))/var(--short-n))] lg:w-[calc((100%-6px)/4)]"
              : undefined
          }
          style={
            shortSet
              ? ({
                  "--short-n": Math.max(2, explore.posts.length),
                } as CSSProperties)
              : undefined
          }
        >
          <GridTile
            src={post.media[0]?.url ?? ""}
            alt={
              post.media[0]?.alt_text ??
              t("Look by {displayName}", {
                displayName: post.designer.display_name,
              })
            }
            likeCount={post.like_count}
            commentCount={post.comment_count}
            carousel={post.media.length > 1}
            onClick={() => setOpenPostId(post.id)}
          />
        </li>
      ))}
    </ul>
  );

  return (
    <AppPage bleed className="pb-6 pt-6 md:pt-6 lg:pt-8">
      {/* A phone keeps the search at the top; from 744 the page has its title. */}
      <PageHeader title={t("Discover")} hideOnPhone actions={<ModelsLink />} />
      <h1 className="sr-only md:hidden">{t("Discover")}</h1>
      <PageToolbar>
        {/* the search takes the whole row; the chips wrap under it */}
        <div className={`pb-1 pt-2 md:w-full md:p-0 ${TOOLBAR_PAD}`}>
          <DiscoverSearch
            query={explore.query}
            onQueryChange={explore.setQuery}
            onSubmit={explore.submit}
            onClear={explore.clearSearch}
            recent={explore.recent}
            onOpenFilters={() => setFiltersOpen(true)}
            filtersActive={sheetActive(explore.filters)}
          />
        </div>

        {failed ? null : searching ? (
          <div
            role="group"
            aria-label={t("Search results")}
            data-testid="scope-chips"
            className={`no-scrollbar flex gap-2 overflow-x-auto py-4 md:py-0 ${TOOLBAR_PAD}`}
          >
            {scopes.map((key) => (
              <Chip
                key={key}
                label={t(SCOPE_LABEL[key])}
                kind={scope === key ? "selected" : "default"}
                onClick={() => setPickedScope(key)}
              />
            ))}
          </div>
        ) : (
          <div
            role="group"
            aria-label={t("Filters")}
            className={`no-scrollbar flex gap-2 overflow-x-auto py-4 md:py-0 ${TOOLBAR_PAD}`}
          >
            {CHIP_ORDER.map((key) => (
              <Chip
                key={key}
                label={chipLabel(key, lit.has(key), viewerCity)}
                kind={lit.has(key) ? "selected" : "default"}
                onClick={() =>
                  explore.setFilters(tapChip(explore.filters, key))
                }
              />
            ))}
          </div>
        )}
        {failed ? null : (
          <Link
            href="/dashboard/models"
            data-testid="models-link-phone"
            className={`flex h-11 cursor-pointer items-center justify-between text-body font-semibold text-text transition-colors duration-120 ease-standard hover:bg-hover active:bg-pressed md:hidden ${TOOLBAR_PAD}`}
          >
            {t("Models")}
            <ChevronRight size={18} aria-hidden className="text-text-2" />
          </Link>
        )}
      </PageToolbar>

      {failed ? (
        <PageState className={PHONE_ERROR}>
          <ErrorState
            master
            title={offline ? t("You are offline") : t("Couldn't load Discover")}
            body={
              offline
                ? t("Couldn't load this. Try again in a moment.")
                : t("Check your connection and try again.")
            }
            onRetry={() => void explore.reload()}
          />
        </PageState>
      ) : (
        <PageBody className="md:[&>div:first-child]:mt-0">
          {searching && scope === "reels" ? (
            <ReelResults
              loading={reelResults.loading}
              error={reelResults.error}
              reels={reelResults.reels}
              onRetry={reelResults.retry}
              onOpen={(id) => router.push(`/reels/${encodeURIComponent(id)}`)}
              onClear={explore.clearSearch}
              query={explore.submitted ?? ""}
              more={reelResults.more}
            />
          ) : searching && scope === "live" ? (
            <LiveResults
              loading={live.loading}
              tiles={liveResults}
              onClear={explore.clearSearch}
              query={explore.submitted ?? ""}
            />
          ) : searching ? (
            <>
              {scope === "looks" ? null : (
                <>
                  <SectionHead
                    title={t("Designers")}
                    seeAll={
                      scope === "top" &&
                      explore.designers.length > DESIGNERS_SHOWN
                        ? {
                            label: allDesigners
                              ? tNow("See Less")
                              : tNow("See All"),
                            onClick: () => setAllDesigners((v) => !v),
                          }
                        : undefined
                    }
                  />
                  <div className={PAD}>
                    {explore.designersLoading ? (
                      <div
                        aria-busy="true"
                        className="flex flex-col gap-3 py-2"
                      >
                        <Skeleton kind="line" className="h-11" />
                        <Skeleton kind="line" className="h-11" />
                      </div>
                    ) : explore.designers.length === 0 ? (
                      <p className="pb-4 text-body text-text-2">
                        {t("No designers match “")}
                        {explore.submitted}”.
                      </p>
                    ) : (
                      // From 744 the designers are a grid of rows (two across,
                      // three from 1280), so Follow sits beside each name.
                      <ul
                        data-testid="designer-results"
                        className="md:grid md:grid-cols-2 md:gap-x-8 xl:grid-cols-3"
                      >
                        {designers.map((row) => (
                          <li key={row.username}>
                            <UserRow
                              username={row.username}
                              name={row.display_name}
                              meta={
                                [row.city, row.meta]
                                  .filter(Boolean)
                                  .join(" · ") || undefined
                              }
                              avatarUrl={row.avatar_url}
                              verified={row.verified}
                              trailing={
                                row.viewer_follows ? "following" : "follow"
                              }
                              onFollow={() =>
                                explore.toggleDesignerFollow(row).catch(() =>
                                  showToast({
                                    kind: "error",
                                    message: tNow(
                                      "Couldn't follow {username}",
                                      {
                                        username: row.username,
                                      },
                                    ),
                                    onRetry: () =>
                                      void explore.toggleDesignerFollow(row),
                                  }),
                                )
                              }
                              onFollowingTap={() =>
                                setUnfollowTarget({
                                  username: row.username,
                                  unfollow: () =>
                                    explore.toggleDesignerFollow(row),
                                })
                              }
                              onOpen={() => {
                                explore.rememberDesigner(row.display_name);
                                router.push(`/dashboard/${row.username}`);
                              }}
                            />
                          </li>
                        ))}
                      </ul>
                    )}
                  </div>
                </>
              )}
              {scope === "designers" || noLooks ? null : (
                <SectionHead title={looksTitle} />
              )}
            </>
          ) : (
            <>
              {live.loading || tiles.length > 0 ? (
                <>
                  <SectionHead
                    title={t("Runways and Events")}
                    seeAll={{ href: "/dashboard/live" }}
                  />
                  <ul
                    aria-label={t("Runways and events")}
                    className={`no-scrollbar flex gap-2 overflow-x-auto ${PAD}`}
                  >
                    {live.loading
                      ? [0, 1, 2].map((i) => (
                          <li key={i}>
                            <LiveTile skeleton />
                          </li>
                        ))
                      : tiles.map((tile) =>
                          tile.kind === "replay" ? (
                            <li key={tile.reel.id}>
                              <LiveTile
                                kind="replay"
                                coverUrl={tile.reel.playback.poster_url}
                                hostName={tile.reel.designer.display_name}
                                hostAvatarUrl={tile.reel.designer.avatar_url}
                                title={tile.reel.caption ?? ""}
                                viewers={tile.reel.view_count}
                                href="/dashboard/reels"
                              />
                            </li>
                          ) : (
                            <li key={tile.stream.id}>
                              <LiveTile
                                kind={tile.kind}
                                coverUrl={tile.stream.cover_url}
                                hostName={tile.stream.host.display_name}
                                hostAvatarUrl={tile.stream.host.avatar_url}
                                title={tile.stream.title}
                                viewers={tile.stream.viewers}
                                startsLabel={
                                  tile.stream.scheduled_at
                                    ? formatEventStart(tile.stream.scheduled_at)
                                    : undefined
                                }
                                href={`/dashboard/live/${tile.stream.id}`}
                              />
                            </li>
                          ),
                        )}
                  </ul>
                </>
              ) : null}
              <SectionHead title={looksTitle} />
            </>
          )}

          {searching &&
          (scope === "designers" ||
            scope === "reels" ||
            scope === "live") ? null : loading ? (
            <LooksSkeleton testId="looks-loading" />
          ) : explore.posts.length === 0 ? (
            searching ? (
              <PageState className={PHONE_EMPTY}>
                <EmptyState
                  context="explore"
                  title={t("No looks match “{submitted}”", {
                    submitted: explore.submitted ?? "",
                  })}
                  line={t("Try a style, a fabric or a city.")}
                  ctaLabel={t("Clear Search")}
                  onCta={explore.clearSearch}
                />
              </PageState>
            ) : (
              <PageState className={PHONE_EMPTY}>
                <EmptyState
                  context="explore"
                  line={t("No looks match these filters")}
                  ctaLabel={t("Reset Filters")}
                  onCta={() => explore.setFilters(DEFAULT_FILTERS)}
                />
              </PageState>
            )
          ) : (
            <>
              {grid}
              <PagedFooter
                hasMore={!caughtUp}
                loading={false}
                failed={explore.loadMoreError}
                onLoadMore={() => void loadMore()}
                count={explore.posts.length}
                testId="explore-footer"
              />
              {explore.loadingMore ? (
                <LooksSkeleton className="pt-0.5" />
              ) : null}
            </>
          )}
        </PageBody>
      )}

      <DiscoverFiltersDialog
        open={filtersOpen}
        onOpenChange={setFiltersOpen}
        filters={explore.filters}
        cities={cities}
        viewerCity={viewerCity}
        bandCurrency={bandCurrency}
        currencies={priceCurrencies(rates, viewerCurrency)}
        rates={rates}
        onApply={explore.setFilters}
      />

      <PostDialog
        postId={openPostId}
        onOpenChange={(open) => {
          if (!open) {
            // Sync the grid tile's counts back on close: the dialog's
            // usePost mutations don't touch this list (PR #102 review).
            if (openPostId) void explore.syncPost(openPostId);
            setOpenPostId(null);
          }
        }}
        onRequest={(post) => setRequestPost(post)}
        onOverflow={(post) => setOptionsPost(post)}
      />

      <RequestStepperSheet
        post={requestPost}
        onOpenChange={(open) => {
          if (!open) setRequestPost(null);
        }}
      />
      <PostOptionsSheet
        post={optionsPost}
        onOpenChange={(open) => {
          if (!open) setOptionsPost(null);
        }}
        // The grid reloads through the post-block step; an open post of the
        // blocked author closes with it.
        onBlocked={() => setOpenPostId(null)}
        onDeleted={() => setOpenPostId(null)}
      />
      <UnfollowConfirmSheet
        target={unfollowTarget}
        onOpenChange={(open) => {
          if (!open) setUnfollowTarget(null);
        }}
      />
    </AppPage>
  );
}
