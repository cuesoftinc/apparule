"use client";

// ProfileGrid — the content under the profile tabs: the tile grid with 2px
// gaps (3 columns, 4 from 1024, 5 from 1280: one tile shape, C86), skeleton
// tiles while a tab loads, or the tab's empty state, its error with Try
// Again, or the private-account message. A state makes the panel the page's
// state area (the scaffold's PageState rule), centred in the space left.
import clsx from "clsx";
import {
  Bookmark,
  Lock,
  Play,
  Repeat2,
  ShoppingBag,
  User,
} from "@/components/icons";
import type { ProfileTab, ProfileTileData } from "@/models";
import { EmptyState } from "@/components/ui/EmptyState";
import { ErrorState } from "@/components/ui/ErrorState";
import { GridTile, PICTURE_GRID } from "@/components/ui/GridTile";
import { PagedFooter } from "@/components/ui/PagedFooter";
import type { MorePagesView } from "@/controllers/use-more-pages";
import { useT } from "@/i18n/I18nProvider";
import { N_ } from "@/i18n/marker";

export type ProfileGridState =
  | { status: "loading" }
  | { status: "error" }
  | { status: "private" }
  | { status: "ready"; tiles: ProfileTileData[] };

const TAB_NAME: Record<ProfileTab, string> = {
  looks: N_("Looks"),
  reels: N_("Reels"),
  reposts: N_("Reposts"),
  tagged: N_("Tagged Looks"),
  shop: N_("Shop"),
};

/** One tile shape at every width; only the column count changes (C86). */
const GRID = `${PICTURE_GRID} grid-cols-3 lg:grid-cols-4 xl:grid-cols-5`;

/** From 744 a short grid takes as many columns as tiles (a pair is centred from 1024), so it is never stranded left; the phone keeps 3. */
function gridFor(count: number): string {
  if (count === 2) {
    return `${PICTURE_GRID} grid-cols-3 md:grid-cols-2 lg:grid-cols-[repeat(2,minmax(0,360px))] lg:justify-center`;
  }
  if (count === 3) {
    return `${PICTURE_GRID} grid-cols-3 lg:grid-cols-3 xl:grid-cols-3`;
  }
  if (count === 4) {
    return `${PICTURE_GRID} grid-cols-3 lg:grid-cols-4 xl:grid-cols-4`;
  }
  return GRID;
}

export interface ProfileGridProps {
  tab: ProfileTab;
  state: ProfileGridState;
  /** Your own profile: copy speaks to "you". */
  own: boolean;
  /** The Looks tab lists saved looks (a shopper's own profile). */
  looksAreSaved?: boolean;
  onOpen: (tile: ProfileTileData) => void;
  onRetry: () => void;
  /** The tab's next pages: they load as the end of the grid scrolls in. */
  more?: MorePagesView;
}

function Empty({
  tab,
  own,
  looksAreSaved,
}: Pick<ProfileGridProps, "tab" | "own" | "looksAreSaved">) {
  const t = useT();
  if (tab === "looks" && looksAreSaved) {
    return (
      <EmptyState
        context="profile"
        icon={Bookmark}
        title={t("No saved looks yet")}
        line={t("Save outfits you love and they’ll collect here.")}
      />
    );
  }
  if (tab === "reels") {
    return (
      <EmptyState
        context="profile"
        icon={Play}
        title={t("No Reels yet")}
        line={
          own
            ? t("Reels you post show up here.")
            : t("Reels this designer posts show up here.")
        }
      />
    );
  }
  if (tab === "reposts") {
    return (
      <EmptyState
        context="profile"
        icon={Repeat2}
        title={t("No reposts yet")}
        line={
          own
            ? t("Looks and Reels you repost show up here.")
            : t("Looks and Reels they repost show up here.")
        }
      />
    );
  }
  if (tab === "shop") {
    return (
      <EmptyState
        context="profile"
        icon={ShoppingBag}
        title={t("No items yet")}
        line={
          own
            ? t("Ready-made items from your store show up here.")
            : t("Ready-made items from their store show up here.")
        }
      />
    );
  }
  if (tab === "tagged") {
    return (
      <EmptyState
        context="profile"
        icon={User}
        title={t("No tagged looks yet")}
        line={
          own
            ? t("Looks designers tag you in show up here.")
            : t("Looks that tag them show up here.")
        }
      />
    );
  }
  return (
    <EmptyState
      context="profile"
      icon={Play}
      title={t("No looks yet")}
      line={t("Looks will appear here.")}
    />
  );
}

export function ProfileGrid({
  tab,
  state,
  own,
  looksAreSaved,
  onOpen,
  onRetry,
  more,
}: ProfileGridProps) {
  const t = useT();
  const centred = "flex flex-col items-center";
  const isState =
    state.status === "private" ||
    state.status === "error" ||
    (state.status === "ready" && state.tiles.length === 0);
  return (
    <div
      id="profile-panel"
      role="tabpanel"
      aria-labelledby={`profile-tab-${tab}`}
      data-tab={tab}
      data-page-state={isState ? "" : undefined}
      aria-busy={state.status === "loading" || undefined}
      className={clsx(
        "flex flex-1 flex-col",
        // the scaffold's PageState geometry: fill the space, centre the state
        isState && "min-h-0 items-center justify-center py-8 md:mt-6 md:py-0",
      )}
    >
      {state.status === "private" ? (
        <div className={centred}>
          <EmptyState
            context="profile"
            icon={Lock}
            title={t("This account is private")}
            line={t("Follow this designer to see their looks.")}
          />
        </div>
      ) : state.status === "error" ? (
        <div className={centred}>
          <ErrorState
            master
            title={t("Couldn’t load {tab}", { tab: t(TAB_NAME[tab]) })}
            onRetry={onRetry}
          />
        </div>
      ) : state.status === "loading" ? (
        <ul className={GRID} data-testid="profile-grid-skeleton">
          {Array.from({ length: 10 }, (_, index) => (
            <li
              key={index}
              className={clsx(
                index >= 6 && index < 8 && "hidden lg:block",
                index >= 8 && "hidden xl:block",
              )}
            >
              <GridTile skeleton />
            </li>
          ))}
        </ul>
      ) : state.tiles.length === 0 ? (
        <div className={centred}>
          <Empty tab={tab} own={own} looksAreSaved={looksAreSaved} />
        </div>
      ) : (
        <>
          <ul
            className={gridFor(state.tiles.length)}
            data-testid="profile-grid"
          >
            {state.tiles.map((tile) => (
              <li key={`${tile.kind}-${tile.id}`}>
                <GridTile
                  src={tile.src ?? undefined}
                  variants={tile.variants}
                  alt={tile.alt}
                  likeCount={tile.likeCount}
                  commentCount={tile.commentCount}
                  carousel={tile.carousel}
                  views={tile.views}
                  reposted={tile.reposted}
                  onClick={() => onOpen(tile)}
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
              count={state.tiles.length}
              skeleton={
                <ul className={GRID} data-testid="profile-footer-skeleton">
                  {Array.from({ length: 4 }, (_, index) => (
                    <li key={index}>
                      <GridTile skeleton />
                    </li>
                  ))}
                </ul>
              }
              testId="profile-footer"
            />
          ) : null}
        </>
      )}
    </div>
  );
}
