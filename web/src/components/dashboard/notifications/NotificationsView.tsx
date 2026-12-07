"use client";

// Notifications (the mobile app's Notifications screen, Figma 563:33585) on
// the desktop page scaffold. New over Earlier, one NotificationRow each.
// Opening the page marks everything read on the server and clears the rail
// and bell dots; this visit keeps its own snapshot, so the new rows stay
// marked until the next visit (the mobile read model). From 880 the list
// sits beside a pane that shows the post a row opened, the first post row
// until another is chosen (the mobile expanded window); under 880 a post
// row opens the post dialog. Order rows open the order, payouts the
// earnings, follows the follower's profile.
import { useEffect, useMemo, useRef, useState } from "react";
import { useRouter } from "next/navigation";
import type { Notification } from "@/models";
import { useNotifications } from "@/controllers/use-notifications";
import { usePost } from "@/controllers/use-post";
import { EmptyState } from "@/components/ui/EmptyState";
import { ErrorState } from "@/components/ui/ErrorState";
import { NotificationRow } from "@/components/ui/NotificationRow";
import { PostCard } from "@/components/ui/PostCard";
import { useMediaQuery } from "@/components/reels/use-media-query";
import { ListSkeleton } from "@/components/dashboard/settings/PaneParts";
import {
  AppPage,
  PageHeader,
  PageState,
} from "@/components/dashboard/page-scaffold";
import { PostDialog } from "../post/PostDialog";
import { useToasts } from "../toast-context";
import { postOf, routeOf } from "./notification-routes";

const SPLIT = "(min-width: 880px)";

function SectionHead({ children }: { children: string }) {
  return (
    <h2 className="px-4 pb-1 pt-4 text-body font-semibold text-text first:pt-0">
      {children}
    </h2>
  );
}

function PostPane({ postId }: { postId: string }) {
  const detail = usePost(postId);
  const [commentsOpen, setCommentsOpen] = useState(false);
  if (detail.error) {
    return (
      <div className="grid flex-1 place-items-center">
        <ErrorState title="Couldn't load this post" onRetry={detail.retry} />
      </div>
    );
  }
  return (
    <div className="mx-auto w-full max-w-[470px]">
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
  const router = useRouter();
  const split = useMediaQuery(SPLIT);
  const { showToast } = useToasts();
  const { notifications, loading, error, reload, markVisited, followBack } =
    useNotifications();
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
      showToast({ kind: "error", message: "Couldn’t follow. Try again." });
    });
  };

  const row = (n: Notification) => (
    <li key={n.id}>
      <NotificationRow
        notification={n}
        onOpen={() => open(n)}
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

  return (
    <AppPage fill={!listless}>
      <PageHeader
        title="Notifications"
        phoneBack={{
          label: "Back to home",
          onBack: () => router.push("/dashboard"),
        }}
      />
      {listless ? (
        <PageState>
          {error ? (
            <ErrorState
              title="Couldn’t load notifications"
              onRetry={() => void reload()}
            />
          ) : (
            <EmptyState
              context="notifications"
              title="No notifications yet"
              line="Likes, comments and order updates will show up here."
              ctaLabel=""
            />
          )}
        </PageState>
      ) : (
        <div
          data-testid="notifications-frame"
          className="flex min-h-0 w-full flex-1 pb-28 md:mt-6 md:pb-0 min-[880px]:gap-8"
        >
          <section
            aria-label="Notifications"
            data-testid="notifications-list"
            className="w-full shrink-0 md:-mx-4 md:w-[calc(100%+2rem)] min-[880px]:mx-0 min-[880px]:-ml-4 min-[880px]:w-[336px] min-[880px]:overflow-y-auto lg:w-[376px] xl:w-[416px]"
          >
            {loading ? (
              <ListSkeleton rows={8} />
            ) : (
              <>
                {fresh.length > 0 ? (
                  <>
                    <SectionHead>New</SectionHead>
                    <ul className="flex flex-col">{fresh.map(row)}</ul>
                  </>
                ) : null}
                {earlier.length > 0 ? (
                  <>
                    <SectionHead>Earlier</SectionHead>
                    <ul className="flex flex-col">{earlier.map(row)}</ul>
                  </>
                ) : null}
              </>
            )}
          </section>
          <div
            data-testid="notifications-pane"
            className="hidden min-w-0 flex-1 overflow-y-auto min-[880px]:block"
          >
            {loading ? (
              <div className="mx-auto w-full max-w-[470px]">
                <PostCard skeleton />
              </div>
            ) : openPost ? (
              <PostPane key={openPost} postId={openPost} />
            ) : (
              <div className="grid h-full place-items-center">
                <EmptyState
                  context="notifications"
                  title="Select a Notification"
                  line="Open a post from the list to see it here."
                  ctaLabel=""
                />
              </div>
            )}
          </div>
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
