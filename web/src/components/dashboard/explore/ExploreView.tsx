"use client";

// B2 — Discover (Figma "Discover" frames, 1440 / 1024 / 390): the search
// field with Recent Searches, the chip row (Fits You, All, categories, the
// city chip that becomes Near Me), Runways and Events, the Looks grid (hover
// shows likes and comments), the Filters card (D93), sectioned search
// results (Designers above Looks), loading and offline states, and the post
// dialog. Render-only over useExplore and useLiveBoard.
import { useEffect, useMemo, useRef, useState } from "react";
import Link from "next/link";
import { useRouter } from "next/navigation";
import { ChevronRight } from "lucide-react";
import type { Post } from "@/models";
import { useAuth } from "@/auth/AuthContext";
import { useExplore } from "@/controllers/use-explore";
import { useLiveBoard } from "@/controllers/use-live-board";
import { useFxRates } from "@/controllers/use-fx-rates";
import { useViewerCurrency } from "@/controllers/use-viewer-currency";
import {
  bandCurrencyFor,
  priceCurrencies,
  chipLabel,
  chipSelection,
  CHIP_ORDER,
  DEFAULT_FILTERS,
  sheetActive,
  tapChip,
} from "@/lib/discover-filters";
import { formatEventStart } from "@/lib/format";
import { Chip } from "@/components/ui/Chip";
import { EmptyState } from "@/components/ui/EmptyState";
import { ErrorState } from "@/components/ui/ErrorState";
import {
  GridTile,
  PICTURE_COLUMNS,
  PICTURE_GRID,
} from "@/components/ui/GridTile";
import { LiveTile } from "@/components/ui/LiveTile";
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

/** Side padding of every section: 16 on a phone; from 744 the scaffold's content column. */
const PAD = "px-4 md:px-0";
const GRID = `${PICTURE_GRID} ${PICTURE_COLUMNS}`;
const DESIGNERS_SHOWN = 3;

/** The result tabs of a search, as the app's scope chips (Reels follows once the web has a reel search). */
const SCOPES = [
  { key: "top", label: "Top" },
  { key: "looks", label: "Looks" },
  { key: "designers", label: "Designers" },
  { key: "live", label: "Live" },
] as const;
type Scope = (typeof SCOPES)[number]["key"];

function SectionHead({
  title,
  seeAll,
}: {
  title: string;
  seeAll?: { label?: string; href?: string; onClick?: () => void };
}) {
  // From 744 the link's padding bleeds, so it ends on the content edge.
  const link =
    "flex h-9 cursor-pointer items-center gap-0.5 rounded-pill px-2 md:-mr-2 text-micro font-medium text-text-2 transition-colors duration-120 ease-standard hover:bg-hover hover:text-text active:bg-pressed motion-reduce:transition-none";
  return (
    <div
      className={`flex h-12 items-center justify-between md:mt-4 md:h-auto md:min-h-10 md:pb-2 ${PAD}`}
    >
      <h2 className="font-sans text-body font-semibold text-text md:font-display md:text-title">
        {title}
      </h2>
      {seeAll?.href ? (
        <Link href={seeAll.href} className={link}>
          {seeAll.label ?? "See All"}
          <ChevronRight size={16} aria-hidden />
        </Link>
      ) : seeAll?.onClick ? (
        <button type="button" onClick={seeAll.onClick} className={link}>
          {seeAll.label ?? "See All"}
          <ChevronRight size={16} aria-hidden />
        </button>
      ) : null}
    </div>
  );
}

// Under 744 Discover keeps its phone states where the phone design draws
// them: the error centred in a 60vh box under the search, an empty state in
// the flow under the Looks heading. From 744 the scaffold's PageState rules.
const PHONE_ERROR = "max-md:min-h-[60vh] max-md:flex-none max-md:py-0";
const PHONE_EMPTY = "max-md:flex-none max-md:justify-start max-md:py-0";

export function ExploreView() {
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
  const [scope, setScope] = useState<Scope>("top");
  const [unfollowTarget, setUnfollowTarget] = useState<UnfollowTarget | null>(
    null,
  );
  const sentinel = useRef<HTMLDivElement>(null);

  const viewerCity = account?.profile_location?.city || null;
  const viewerCurrency = useViewerCurrency();
  const rates = useFxRates();
  const bandCurrency = bandCurrencyFor(viewerCurrency, rates);
  const lit = chipSelection(explore.filters);
  const searching = explore.submitted !== null;
  const { loadMore, caughtUp, loading, loadingMore } = explore;
  // a new search starts on Top, as the app does
  useEffect(() => {
    setScope("top");
  }, [explore.submitted]);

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

  // The next page loads when the end of the grid scrolls into view.
  useEffect(() => {
    const el = sentinel.current;
    if (!el || loading || caughtUp || loadingMore) return;
    const observer = new IntersectionObserver((entries) => {
      if (entries.some((e) => e.isIntersecting)) void loadMore();
    });
    observer.observe(el);
    return () => observer.disconnect();
  }, [loadMore, loading, caughtUp, loadingMore, explore.posts.length]);

  const tiles = live.tiles;
  const offline = typeof navigator !== "undefined" && !navigator.onLine;
  const failed = explore.error !== null && !loading;

  const looksTitle = searching
    ? "Looks"
    : explore.filters.nearMe
      ? viewerCity
        ? `Looks Near You · ${viewerCity}`
        : "Looks Near You"
      : "Looks for You";

  const designers =
    allDesigners || scope === "designers"
      ? explore.designers
      : explore.designers.slice(0, DESIGNERS_SHOWN);
  // Live results: the runways and events whose title or host match the search
  const needle = (explore.submitted ?? "").toLowerCase();
  const liveMatches = tiles.filter((tile) => {
    const text =
      tile.kind === "replay"
        ? `${tile.reel.caption ?? ""} ${tile.reel.designer.display_name}`
        : `${tile.stream.title} ${tile.stream.host.display_name}`;
    return text.toLowerCase().includes(needle);
  });
  const showLooks = !searching || scope === "top" || scope === "looks";
  const showDesigners = searching && (scope === "top" || scope === "designers");

  const grid = (
    <ul className={GRID} data-testid="looks-grid">
      {explore.posts.map((post) => (
        <li key={post.id}>
          <GridTile
            src={post.media[0]?.url ?? ""}
            alt={
              post.media[0]?.alt_text ?? `Look by ${post.designer.display_name}`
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
    <AppPage className="pb-6 pt-6 md:pt-6 lg:pt-8">
      {/* A phone keeps the search at the top; from 744 the page has its title. */}
      <PageHeader title="Discover" hideOnPhone />
      <h1 className="sr-only md:hidden">Discover</h1>
      <PageToolbar>
        {/* the search takes the whole row; the chips wrap under it */}
        <div className={`pb-1 pt-2 md:w-full md:p-0 ${PAD}`}>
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
            aria-label="Results"
            data-testid="result-tabs"
            className={`no-scrollbar flex gap-2 overflow-x-auto py-[14px] md:py-0 ${PAD}`}
          >
            {SCOPES.map(({ key, label }) => (
              <Chip
                key={key}
                label={label}
                kind={scope === key ? "selected" : "default"}
                onClick={() => setScope(key)}
              />
            ))}
          </div>
        ) : (
          <div
            role="group"
            aria-label="Filters"
            className={`no-scrollbar flex gap-2 overflow-x-auto py-[14px] md:py-0 ${PAD}`}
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
      </PageToolbar>

      {failed ? (
        <PageState className={PHONE_ERROR}>
          <ErrorState
            master
            title={offline ? "You are offline" : "Couldn't load Discover"}
            body={
              offline
                ? "Couldn't load this. Try again in a moment."
                : "Check your connection and try again."
            }
            onRetry={() => void explore.reload()}
          />
        </PageState>
      ) : (
        <PageBody className="md:[&>div:first-child]:mt-0">
          {searching ? (
            <>
              {showDesigners ? (
                <>
                  <SectionHead
                    title="Designers"
                    seeAll={
                      scope === "top" &&
                      explore.designers.length > DESIGNERS_SHOWN
                        ? {
                            label: allDesigners ? "See Less" : "See All",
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
                        No designers match “{explore.submitted}”.
                      </p>
                    ) : (
                      // search results are one column at every width (C121)
                      <ul
                        data-testid="designer-results"
                        className="flex flex-col"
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
                                    message: `Couldn't follow ${row.username}`,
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
              ) : null}
              {scope === "live" ? (
                <>
                  <SectionHead title="Live" />
                  {liveMatches.length === 0 ? (
                    <p className={`pb-4 text-body text-text-2 ${PAD}`}>
                      No runways or events match “{explore.submitted}”.
                    </p>
                  ) : (
                    <ul
                      aria-label="Live results"
                      data-testid="live-results"
                      className={`flex flex-wrap gap-2 ${PAD}`}
                    >
                      {liveMatches.map((tile) =>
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
                  )}
                </>
              ) : null}
              {showLooks ? <SectionHead title={looksTitle} /> : null}
            </>
          ) : (
            <>
              {live.loading || tiles.length > 0 ? (
                <>
                  <SectionHead
                    title="Runways and Events"
                    seeAll={{ href: "/dashboard/live" }}
                  />
                  <ul
                    aria-label="Runways and events"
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

          {!showLooks ? null : loading ? (
            <div aria-busy="true" className={GRID} data-testid="looks-loading">
              {[0, 1, 2, 3].map((i) => (
                <GridTile key={i} skeleton />
              ))}
            </div>
          ) : explore.posts.length === 0 ? (
            searching ? (
              <PageState className={PHONE_EMPTY}>
                <EmptyState
                  context="explore"
                  title={`No looks match “${explore.submitted}”`}
                  line="Try a style, a fabric or a city."
                  ctaLabel="Clear Search"
                  onCta={explore.clearSearch}
                />
              </PageState>
            ) : (
              <PageState className={PHONE_EMPTY}>
                <EmptyState
                  context="explore"
                  line="No looks match these filters"
                  ctaLabel="Reset Filters"
                  onCta={() => explore.setFilters(DEFAULT_FILTERS)}
                />
              </PageState>
            )
          ) : (
            <>
              {grid}
              <div ref={sentinel} aria-hidden className="h-px" />
              {explore.loadingMore ? (
                <div aria-busy="true" className={`${GRID} pt-0.5`}>
                  {[0, 1, 2, 3].map((i) => (
                    <GridTile key={i} skeleton />
                  ))}
                </div>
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
