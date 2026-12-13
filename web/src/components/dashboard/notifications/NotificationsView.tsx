"use client";

// Notifications (the mobile app's Notifications screen, Figma 563:33585) on
// the desktop page scaffold. New over Earlier, one NotificationRow each.
// Opening the page marks everything read on the server and clears the rail
// and bell dots; this visit keeps its own snapshot, so the new rows stay
// marked until the next visit (the mobile read model). From 880 the list
// sits beside a pane that shows the post a row opened, the first post row
// until another is chosen (the mobile expanded window); under 880 a post
// row opens the post dialog. The split is Orders' recipe: the list's rows
// and the pane each keep a 16 px inset that bleeds past the content edge
// they touch, 32 px apart, so the list's content ends 64 px from the pane's
// and the pane's content ends on the content's right edge, as in Orders.
// The pane is the post's own width (at most 470) and the list takes the
// rest. With no row that opens a post there is no pane: the list fills the
// column. Order rows open the order, payouts the earnings, follows the
// follower's profile.
import { useEffect, useMemo, useRef, useState } from "react";
import { useRouter } from "next/navigation";
import clsx from "clsx";
import type { Notification } from "@/models";
import { useNotifications } from "@/controllers/use-notifications";
import { usePost } from "@/controllers/use-post";
import { EmptyState } from "@/components/ui/EmptyState";
import { ErrorState } from "@/components/ui/ErrorState";
import {
  NotificationRow,
  NotificationRowSkeleton,
} from "@/components/ui/NotificationRow";
import { PagedFooter } from "@/components/ui/PagedFooter";
import { PostCard } from "@/components/ui/PostCard";
import { useMediaQuery } from "@/components/reels/use-media-query";
import {
  AppPage,
  PageHeader,
  PageState,
} from "@/components/dashboard/page-scaffold";
import { PostDialog } from "../post/PostDialog";
import { useToasts } from "../toast-context";
import { postOf, routeOf } from "./notification-routes";
import { useT } from "@/i18n/I18nProvider";
import { N_ } from "@/i18n/marker";
import { SectionHead } from "@/components/ui/SectionHead";

const SPLIT = "(min-width: 880px)";

function PostPane({ postId }: { postId: string }) {
  const t = useT();
  const detail = usePost(postId);
  const [commentsOpen, setCommentsOpen] = useState(false);
  if (detail.error) {
    return (
      <div className="grid flex-1 place-items-center">
        <ErrorState
          title={t("Couldn't load this post")}
          onRetry={detail.retry}
        />
      </div>
    );
  }
  return (
    <div className="w-full">
      <PostCard
        post={detail.post ?? undefined}
        skeleton={detail.loading || !detail.post}
        mediaSizes="470px"
        authorHref={
          detail.post
            ? `/dashboard/${detail.post.designer.username}`
            : undefined
        }
        onToggleLike={() => void detail.toggleLike()}
        onToggleSave={() => void detail.toggleSave()}
        onToggleRepost={() => void detail.toggleRepost()}
        onShare={() => void detail.share()}
        onComment={() => setCommentsOpen(true)}
      />
      <PostDialog
        postId={commentsOpen ? postId : null}
        onOpenChange={(open) => setCommentsOpen(open)}
      />
    </div>
  );
}

export function NotificationsView() {
  const t = useT();
  const router = useRouter();
  const split = useMediaQuery(SPLIT);
  const { showToast } = useToasts();
  const {
    notifications,
    loading,
    error,
    reload,
    markVisited,
    dismiss,
    followBack,
    hasMore,
    loadingMore,
    loadMoreFailed,
    loadMore,
  } = useNotifications();
  const [chosen, setChosen] = useState<string | null>(null);
  const [dialogPost, setDialogPost] = useState<string | null>(null);
  const [followed, setFollowed] = useState<Set<string>>(() => new Set());
  const marked = useRef(false);

  // Read once the list has loaded; this snapshot keeps its unread rows.
  useEffect(() => {
    if (marked.current || loading || error) return;
    marked.current = true;
    void markVisited();
  }, [loading, error, markVisited]);

  const fresh = useMemo(
    () => notifications.filter((n) => n.read_at === null),
    [notifications],
  );
  const earlier = useMemo(
    () => notifications.filter((n) => n.read_at !== null),
    [notifications],
  );
  // The pane's post: the chosen row's, else the first post row, new first.
  const openPost =
    chosen ??
    [...fresh, ...earlier].map(postOf).find((id): id is string => !!id) ??
    null;

  const open = (n: Notification) => {
    const post = postOf(n);
    if (post && split) setChosen(post);
    else if (post) setDialogPost(post);
    else router.push(routeOf(n));
  };

  const follow = (username: string) => {
    setFollowed((prev) => new Set(prev).add(username));
    followBack(username).catch(() => {
      setFollowed((prev) => {
        const next = new Set(prev);
        next.delete(username);
        return next;
      });
      showToast({ kind: "error", message: N_("Couldn’t follow. Try again.") });
    });
  };

  const clear = (n: Notification) => {
    dismiss(n.id).catch(() => {
      showToast({
        kind: "error",
        message: N_("Something went wrong — try again."),
      });
    });
  };

  const row = (n: Notification) => (
    <li key={n.id}>
      <NotificationRow
        notification={n}
        onOpen={() => open(n)}
        onDismiss={() => clear(n)}
        selected={split && postOf(n) !== null && postOf(n) === openPost}
        onFollowBack={
          n.kind === "follow" && n.actor && !followed.has(n.actor.username)
            ? () => follow(n.actor!.username)
            : undefined
        }
      />
    </li>
  );

  const listless = !loading && (Boolean(error) || notifications.length === 0);
  // Nothing for the pane to show: no pane, and no half-empty page.
  const paneless = !loading && openPost === null;

  return (
    <AppPage fill={!listless}>
      <PageHeader
        title={t("Notifications")}
        back={{
          hideFrom: "md",
          label: N_("Back to home"),
          onBack: () => router.push("/dashboard"),
        }}
      />
      {listless ? (
        <PageState>
          {error ? (
            <ErrorState
              title={t("Couldn’t load notifications")}
              onRetry={() => void reload()}
            />
          ) : (
            <EmptyState
              context="notifications"
              title={t("No notifications yet")}
              line={t("Likes, comments and order updates will show up here.")}
              ctaLabel=""
            />
          )}
        </PageState>
      ) : (
        <div
          data-testid="notifications-frame"
          data-paneless={paneless || undefined}
          className={clsx(
            "flex min-h-0 w-full flex-1 pb-28 md:mt-6 md:pb-0 min-[880px]:grid min-[880px]:grid-rows-[minmax(0,1fr)] min-[880px]:gap-8",
            // the pane's track is its 470 post plus the 16 px inset it bleeds
            paneless
              ? "min-[880px]:grid-cols-1"
              : "min-[880px]:grid-cols-[minmax(320px,1fr)_minmax(0,486px)]",
          )}
        >
          <section
            aria-label={t("Notifications")}
            data-testid="notifications-list"
            className={clsx(
              "w-full shrink-0 md:-mx-4 md:w-[calc(100%+2rem)] min-[880px]:mx-0 min-[880px]:-ms-4 min-[880px]:min-h-0 min-[880px]:overflow-y-auto",
              paneless
                ? "min-[880px]:w-[calc(100%+2rem)]"
                : "min-[880px]:w-[calc(100%+1rem)]",
            )}
          >
            {loading ? (
              <div role="status" aria-busy="true" aria-label={t("Loading")}>
                {/* the loaded list's first head, so its rows load in place */}
                <div aria-hidden="true">
                  <SectionHead
                    className="px-page pb-1 pt-4 md:first:pt-0"
                    title={t("New")}
                  />
                </div>
                {[0, 1].map((i) => (
                  <NotificationRowSkeleton key={i} />
                ))}
                <div aria-hidden="true">
                  <SectionHead
                    className="px-page pb-1 pt-4 md:first:pt-0"
                    title={t("Earlier")}
                  />
                </div>
                {[0, 1, 2, 3].map((i) => (
                  <NotificationRowSkeleton key={i} />
                ))}
              </div>
            ) : (
              <>
                {fresh.length > 0 ? (
                  <>
                    <SectionHead
                      className="px-page pb-1 pt-4 md:first:pt-0"
                      title={t("New")}
                    />
                    <ul className="flex flex-col">{fresh.map(row)}</ul>
                  </>
                ) : null}
                {earlier.length > 0 ? (
                  <>
                    <SectionHead
                      className="px-page pb-1 pt-4 md:first:pt-0"
                      title={t("Earlier")}
                    />
                    <ul className="flex flex-col">{earlier.map(row)}</ul>
                  </>
                ) : null}
                <PagedFooter
                  hasMore={hasMore}
                  loading={loadingMore}
                  failed={loadMoreFailed}
                  onLoadMore={loadMore}
                  count={notifications.length}
                  skeleton={
                    <>
                      <NotificationRowSkeleton />
                      <NotificationRowSkeleton />
                      <NotificationRowSkeleton />
                    </>
                  }
                  testId="notifications-footer"
                />
              </>
            )}
          </section>
          {paneless ? null : (
            <div
              data-testid="notifications-pane"
              className="hidden min-h-0 min-w-0 overflow-y-auto min-[880px]:-me-4 min-[880px]:block min-[880px]:px-page"
            >
              {loading || !openPost ? (
                <PostCard skeleton />
              ) : (
                <PostPane key={openPost} postId={openPost} />
              )}
            </div>
          )}
        </div>
      )}
      <PostDialog
        postId={dialogPost}
        onOpenChange={(isOpen) => {
          if (!isOpen) setDialogPost(null);
        }}
      />
    </AppPage>
  );
}
