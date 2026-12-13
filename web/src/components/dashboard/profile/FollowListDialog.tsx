"use client";

// FollowListDialog — Figma "Followers" and "Following List": a centred card
// titled with the username, Followers and Following text tabs with an accent
// underline, then UserRow lists with the Follow morph (MI-7). Loading rows,
// the empty state and the error with Try Again are the list's own states.
import { Pressable } from "@/components/ui/Pressable";
import clsx from "clsx";
import { Users } from "@/components/icons";
import { useRouter } from "next/navigation";
import { useRef, type KeyboardEvent } from "react";
import type { UserSummary } from "@/models";
import { useFollowList } from "@/controllers/use-public-profile";
import { EmptyState } from "@/components/ui/EmptyState";
import { ErrorState } from "@/components/ui/ErrorState";
import { PagedFooter } from "@/components/ui/PagedFooter";
import { Sheet } from "@/components/ui/Sheet";
import { SkeletonBlock } from "@/components/ui/Skeleton";
import { UserRow } from "@/components/ui/UserRow";
import { useToasts } from "../toast-context";
import type { UnfollowTarget } from "../UnfollowConfirmSheet";
import { useT } from "@/i18n/I18nProvider";
import { N_ } from "@/i18n/marker";
import { tNow } from "@/i18n/marker";

export type FollowListKind = "followers" | "following";

const TABS: { key: FollowListKind; label: string }[] = [
  { key: "followers", label: N_("Followers") },
  { key: "following", label: N_("Following") },
];

function rowMeta(row: UserSummary): string | undefined {
  return row.meta ?? (row.is_designer ? tNow("Designer") : undefined);
}

function RowsSkeleton({
  count = 6,
  next = false,
}: {
  count?: number;
  /** The rows a next page will be, under the loaded ones. */
  next?: boolean;
}) {
  return (
    <ul
      aria-hidden
      data-testid="follow-list-skeleton"
      className={next ? "flex flex-col" : "flex flex-col pb-3 pt-2"}
    >
      {Array.from({ length: count }, (_, index) => (
        <li key={index} className="flex h-[58px] items-center gap-3 px-page">
          <SkeletonBlock className="size-11 shrink-0 rounded-pill" />
          <div className="flex min-w-0 flex-1 flex-col gap-2">
            <SkeletonBlock className="h-3 w-full rounded-card" />
            <SkeletonBlock className="h-2.5 w-24 rounded-card" />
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
  const t = useT();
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
          message: tNow(
            row.viewer_follows
              ? "Couldn’t unfollow {username}"
              : "Couldn’t follow {username}",
            { username: row.username },
          ),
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
        aria-label={t("Followers and Following")}
        className="flex items-start justify-center gap-6 pt-1"
      >
        {TABS.map((tab) => {
          const selected = tab.key === active;
          return (
            <Pressable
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
                "flex h-11 flex-col items-center justify-center gap-1 rounded-card px-2.5 text-body font-semibold leading-5",
                "transition-colors duration-120 ease-standard motion-reduce:transition-none",
                "hover:bg-hover active:bg-pressed",
                selected ? "text-text" : "text-text-2",
              )}
            >
              {tab.label}
              <span
                aria-hidden
                className={clsx(
                  "h-[3px] w-6 rounded-pill",
                  selected ? "bg-accent" : "bg-transparent",
                )}
              />
            </Pressable>
          );
        })}
      </div>
      <div
        id="follow-panel"
        role="tabpanel"
        aria-labelledby={`follow-tab-${active}`}
      >
        {list.loading ? (
          <RowsSkeleton />
        ) : list.failed ? (
          <ErrorState
            master
            title={
              active === "followers"
                ? t("Couldn’t load followers")
                : t("Couldn’t load following")
            }
            onRetry={list.retry}
          />
        ) : list.rows.length === 0 ? (
          <EmptyState
            context="profile"
            icon={Users}
            title={
              active === "followers"
                ? t("No followers yet")
                : t("Not following anyone yet")
            }
            line={
              active === "followers"
                ? own
                  ? t("People who follow you show up here.")
                  : t("People who follow this account show up here.")
                : own
                  ? t("Accounts you follow show up here.")
                  : t("Accounts this person follows show up here.")
            }
          />
        ) : (
          <>
            <ul
              data-testid={`${active}-list`}
              className="flex flex-col pb-3 pt-2"
            >
              {list.rows.map((row) => (
                <li key={row.username}>
                  <UserRow
                    className="min-h-16 px-page"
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
                          list
                            .toggleFollow(row)
                            .then(() => onFollowChanged?.()),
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
            <PagedFooter
              hasMore={list.more.hasMore}
              loading={list.more.loadingMore}
              failed={list.more.loadMoreFailed}
              onLoadMore={list.more.loadMore}
              count={list.rows.length}
              skeleton={<RowsSkeleton count={3} next />}
              testId="follow-footer"
            />
          </>
        )}
      </div>
    </Sheet>
  );
}
