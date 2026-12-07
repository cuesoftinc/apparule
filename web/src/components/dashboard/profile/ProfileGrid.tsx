"use client";

// ProfileGrid — the content under the profile tabs: the 3 column tile grid
// with 2px gaps, six skeleton tiles while a tab loads, the tab's empty state,
// its error with Try Again, or the private-account message.
import { Bookmark, Lock, Play, Repeat2, User } from "lucide-react";
import type { ProfileTab, ProfileTileData } from "@/models";
import { EmptyState } from "@/components/ui/EmptyState";
import { ErrorState } from "@/components/ui/ErrorState";
import { GridTile, PICTURE_GRID } from "@/components/ui/GridTile";

export type ProfileGridState =
  | { status: "loading" }
  | { status: "error" }
  | { status: "private" }
  | { status: "ready"; tiles: ProfileTileData[] };

const TAB_NAME: Record<ProfileTab, string> = {
  looks: "Looks",
  reels: "Reels",
  reposts: "Reposts",
  tagged: "Tagged Looks",
};

export interface ProfileGridProps {
  tab: ProfileTab;
  state: ProfileGridState;
  /** Your own profile: copy speaks to "you". */
  own: boolean;
  /** The Looks tab lists saved looks (a shopper's own profile). */
  looksAreSaved?: boolean;
  onOpen: (tile: ProfileTileData) => void;
  onRetry: () => void;
}

function Empty({
  tab,
  own,
  looksAreSaved,
}: Pick<ProfileGridProps, "tab" | "own" | "looksAreSaved">) {
  if (tab === "looks" && looksAreSaved) {
    return (
      <EmptyState
        context="profile"
        icon={Bookmark}
        title="No saved looks yet"
        line="Save outfits you love and they’ll collect here."
      />
    );
  }
  if (tab === "reels") {
    return (
      <EmptyState
        context="profile"
        icon={Play}
        title="No Reels yet"
        line="Reels this designer posts show up here."
      />
    );
  }
  if (tab === "reposts") {
    return (
      <EmptyState
        context="profile"
        icon={Repeat2}
        title="No reposts yet"
        line={
          own
            ? "Looks and Reels you repost show up here."
            : "Looks and Reels they repost show up here."
        }
      />
    );
  }
  if (tab === "tagged") {
    return (
      <EmptyState
        context="profile"
        icon={User}
        title="No tagged looks yet"
        line={
          own
            ? "Looks designers tag you in show up here."
            : "Looks that tag them show up here."
        }
      />
    );
  }
  return (
    <EmptyState
      context="profile"
      icon={Play}
      title="No looks yet"
      line="Looks will appear here."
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
}: ProfileGridProps) {
  const centred = "flex flex-1 items-center justify-center";
  return (
    <div
      id="profile-panel"
      role="tabpanel"
      aria-labelledby={`profile-tab-${tab}`}
      data-tab={tab}
      aria-busy={state.status === "loading" || undefined}
      className="flex flex-1 flex-col"
    >
      {state.status === "private" ? (
        <div className={centred}>
          <EmptyState
            context="profile"
            icon={Lock}
            title="This account is private"
            line="Follow this designer to see their looks."
          />
        </div>
      ) : state.status === "error" ? (
        <div className={centred}>
          <ErrorState
            master
            title={`Couldn’t load ${TAB_NAME[tab]}`}
            onRetry={onRetry}
          />
        </div>
      ) : state.status === "loading" ? (
        <ul
          className={`${PICTURE_GRID} grid-cols-3`}
          data-testid="profile-grid-skeleton"
        >
          {Array.from({ length: 6 }, (_, index) => (
            <li key={index}>
              <GridTile skeleton />
            </li>
          ))}
        </ul>
      ) : state.tiles.length === 0 ? (
        <div className={centred}>
          <Empty tab={tab} own={own} looksAreSaved={looksAreSaved} />
        </div>
      ) : (
        <ul
          className={`${PICTURE_GRID} grid-cols-3`}
          data-testid="profile-grid"
        >
          {state.tiles.map((tile) => (
            <li key={`${tile.kind}-${tile.id}`}>
              <GridTile
                src={tile.src ?? undefined}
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
      )}
    </div>
  );
}
