"use client";

// FollowListDialog — Figma "Followers" and "Following List": a centred card
// titled with the username, Followers and Following text tabs with an accent
// underline, then UserRow lists with the Follow morph (MI-7). Loading rows,
// the empty state and the error with Try Again are the list's own states.
import clsx from "clsx";
import { Users } from "lucide-react";
import { useRouter } from "next/navigation";
import { useRef, type KeyboardEvent } from "react";
import type { UserSummary } from "@/models";
import { useFollowList } from "@/controllers/use-public-profile";
import { EmptyState } from "@/components/ui/EmptyState";
import { ErrorState } from "@/components/ui/ErrorState";
import { Sheet } from "@/components/ui/Sheet";
import { SkeletonBlock } from "@/components/ui/Skeleton";
import { UserRow } from "@/components/ui/UserRow";
import { useToasts } from "../toast-context";
import type { UnfollowTarget } from "../UnfollowConfirmSheet";

export type FollowListKind = "followers" | "following";

const TABS: { key: FollowListKind; label: string }[] = [
  { key: "followers", label: "Followers" },
  { key: "following", label: "Following" },
];

function rowMeta(row: UserSummary): string | undefined {
  return row.meta ?? (row.is_designer ? "Designer" : undefined);
}

function RowsSkeleton() {
  return (
    <ul
      aria-hidden
      data-testid="follow-list-skeleton"
      className="flex flex-col gap-4 pt-4"
    >
      {Array.from({ length: 5 }, (_, index) => (
        <li key={index} className="flex items-center gap-3">
          <SkeletonBlock className="size-11 shrink-0 rounded-pill" />
          <div className="flex flex-1 flex-col gap-2">
            <SkeletonBlock className="h-4 w-32 rounded-card" />
            <SkeletonBlock className="h-3 w-44 rounded-card" />
          </div>
        </li>
      ))}
    </ul>
  );
}

export interface FollowListDialogProps {
  username: string;
  /** The open tab; null keeps the dialog closed. */
  kind: FollowListKind | null;
  own: boolean;
  onKindChange: (kind: FollowListKind) => void;
  onClose: () => void;
  onUnfollow: (target: UnfollowTarget) => void;
  /** A row's follow changed: the profile header re-reads its counts. */
  onFollowChanged?: () => void;
}

export function FollowListDialog({
  username,
  kind,
  own,
  onKindChange,
  onClose,
  onUnfollow,
  onFollowChanged,
}: FollowListDialogProps) {
  const open = kind !== null;
  const followers = useFollowList(username, "followers", open);
  const following = useFollowList(username, "following", open);
  const router = useRouter();
  const { showToast } = useToasts();
  const tabRefs = useRef<Record<string, HTMLButtonElement | null>>({});
  const active = kind ?? "followers";
  const list = active === "followers" ? followers : following;

  function onKeyDown(event: KeyboardEvent<HTMLButtonElement>) {
    if (event.key !== "ArrowRight" && event.key !== "ArrowLeft") return;
    event.preventDefault();
    const next = active === "followers" ? "following" : "followers";
    onKindChange(next);
    tabRefs.current[next]?.focus();
  }

  function followToggle(row: UserSummary) {
    list
      .toggleFollow(row)
      .then(() => onFollowChanged?.())
      .catch(() =>
        showToast({
          kind: "error",
          message: `Couldn’t ${row.viewer_follows ? "unfollow" : "follow"} ${row.username}`,
        }),
      );
  }

  return (
    <Sheet
      open={open}
      onOpenChange={(next) => {
        if (!next) onClose();
      }}
      title={username}
      size="compact"
    >
      <div
        role="tablist"
        aria-label="Followers and Following"
        className="flex justify-center gap-10"
      >
        {TABS.map((tab) => {
          const selected = tab.key === active;
          return (
            <button
              key={tab.key}
              ref={(node) => {
                tabRefs.current[tab.key] = node;
              }}
              role="tab"
              type="button"
              id={`follow-tab-${tab.key}`}
              aria-selected={selected}
              aria-controls="follow-panel"
              tabIndex={selected ? 0 : -1}
              onClick={() => onKindChange(tab.key)}
              onKeyDown={onKeyDown}
              className={clsx(
                "relative h-11 rounded-[4px] px-2 text-body-lg",
                "transition-colors duration-120 ease-standard motion-reduce:transition-none",
                "hover:bg-hover active:bg-pressed",
                selected ? "font-semibold text-text" : "text-text-2",
              )}
            >
              {tab.label}
              {selected ? (
                <span
                  aria-hidden
                  className="absolute bottom-0 left-1/2 h-0.5 w-6 -translate-x-1/2 bg-accent"
                />
              ) : null}
            </button>
          );
        })}
      </div>
      <div
        id="follow-panel"
        role="tabpanel"
        aria-labelledby={`follow-tab-${active}`}
        className="pt-1"
      >
        {list.loading ? (
          <RowsSkeleton />
        ) : list.failed ? (
          <ErrorState
            title={`Couldn’t load ${active === "followers" ? "Followers" : "Following"}`}
            onRetry={list.retry}
          />
        ) : list.rows.length === 0 ? (
          <EmptyState
            context="profile"
            icon={Users}
            title={
              active === "followers"
                ? "No followers yet"
                : "Not following anyone yet"
            }
            line={
              active === "followers"
                ? own
                  ? "People who follow you show up here."
                  : "People who follow this account show up here."
                : own
                  ? "Accounts you follow show up here."
                  : "Accounts this person follows show up here."
            }
          />
        ) : (
          <ul data-testid={`${active}-list`} className="flex flex-col pt-2">
            {list.rows.map((row) => (
              <li key={row.username}>
                <UserRow
                  username={row.username}
                  name={row.display_name}
                  meta={rowMeta(row)}
                  avatarUrl={row.avatar_url}
                  verified={row.verified}
                  trailing={
                    row.is_designer
                      ? row.viewer_follows
                        ? "following"
                        : "follow"
                      : "none"
                  }
                  onFollow={() => followToggle(row)}
                  onFollowingTap={() =>
                    onUnfollow({
                      username: row.username,
                      unfollow: () =>
                        list.toggleFollow(row).then(() => onFollowChanged?.()),
                    })
                  }
                  onOpen={() => {
                    onClose();
                    router.push(`/dashboard/${row.username}`);
                  }}
                />
              </li>
            ))}
          </ul>
        )}
      </div>
    </Sheet>
  );
}
