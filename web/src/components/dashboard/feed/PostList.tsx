"use client";

// PostList — the feed column's list for one useFeed controller: skeleton,
// error, empty, cards (with the Sponsored serve and Reposted-by lines) and
// the MI-6 prefetch at 3 cards from the end. Modals stay with FeedView; this
// hands them the post.
import { useRouter } from "next/navigation";
import { useEffect, useRef, useState, type ReactNode } from "react";
import type { Post } from "@/models";
import { maybeFirstSaveToast } from "../first-save";
import { useToasts } from "../toast-context";
import { useAuth } from "@/auth/AuthContext";
import { useFeed } from "@/controllers/use-feed";
import { reportAdClick, useAdImpression } from "@/controllers/use-ad-tracking";
import { Button } from "@/components/ui/Button";
import { PostCard } from "@/components/ui/PostCard";
import { PageState } from "../page-scaffold";
import { AdMenuSheet, type AdTarget } from "./AdMenuSheet";
import { ErrorState } from "@/components/ui/ErrorState";
import { useT } from "@/i18n/I18nProvider";
import { N_ } from "@/i18n/marker";
import { prefetchOptions } from "@/lib/scroll-parent";

export type FeedController = ReturnType<typeof useFeed>;

export interface PostListHandlers {
  onComment: (post: Post) => void;
  onShare: (post: Post) => void;
  onOverflow: (post: Post) => void;
  onRequest: (post: Post) => void;
}

/** One feed row; a sponsored one reports its impression once seen. */
function FeedRow({
  serveId,
  className,
  children,
}: {
  serveId: string | undefined;
  className: string;
  children: ReactNode;
}) {
  const ref = useAdImpression(serveId);
  return (
    <li ref={ref} className={className}>
      {children}
    </li>
  );
}

export function PostList({
  feed,
  handlers,
  flashPostId,
  hasStoryRing,
  empty,
  errorTitle,
  hideEnd = false,
  endSlot,
  testId = "feed",
}: {
  feed: FeedController;
  handlers: PostListHandlers;
  flashPostId: string | null;
  hasStoryRing: (username: string) => boolean;
  empty: ReactNode;
  errorTitle: string;
  hideEnd?: boolean;
  /** Rendered after the last card once the ranked page is exhausted. */
  endSlot?: ReactNode;
  /** Test id prefix: `${testId}-list`, `-loading-more`, `-load-more-retry`. */
  testId?: string;
}) {
  const t = useT();
  const router = useRouter();
  const { account } = useAuth();
  const { showToast } = useToasts();
  const listRef = useRef<HTMLUListElement | null>(null);
  const [adTarget, setAdTarget] = useState<AdTarget | null>(null);
  const [hiddenAds, setHiddenAds] = useState<Set<string>>(new Set());
  const { loadMore, caughtUp } = feed;
  const postCount = feed.posts.length;

  // MI-6 infinite scroll: prefetch the next ranked page when any of the last
  // 3 cards comes within a screen of the viewport; loadMore self-gates (cursor + in-flight ref).
  useEffect(() => {
    const list = listRef.current;
    if (!list || caughtUp || postCount === 0) return;
    const cards = [...list.querySelectorAll(":scope > li")].slice(-3);
    if (cards.length === 0) return;
    const observer = new IntersectionObserver((entries) => {
      if (entries.some((entry) => entry.isIntersecting)) void loadMore(false);
    }, prefetchOptions(list));
    for (const card of cards) observer.observe(card);
    return () => observer.disconnect();
  }, [loadMore, caughtUp, postCount]);

  const like = (post: Post) =>
    feed.toggleLike(post).catch(() =>
      showToast({
        kind: "error",
        message: N_("Couldn't like the post"),
        onRetry: () => void feed.toggleLike(post),
      }),
    );
  const save = (post: Post) =>
    feed
      .toggleSave(post)
      .then(() => {
        // MI-3: post.saved is the pre-toggle value — false means this
        // toggle saved it.
        if (!post.saved) {
          maybeFirstSaveToast(showToast, account?.username ?? null);
        }
      })
      .catch(() =>
        showToast({
          kind: "error",
          message: N_("Couldn't save the post"),
          onRetry: () => void feed.toggleSave(post),
        }),
      );
  const repost = (post: Post) =>
    feed.toggleRepost(post).then(
      () => {
        // C43: Undo for 3 s on a repost.
        if (!post.reposted) {
          showToast({
            kind: "neutral",
            message: N_("Reposted"),
            action: {
              label: N_("Undo"),
              onClick: () =>
                void feed.toggleRepost({ ...post, reposted: true }),
            },
          });
        }
      },
      () =>
        showToast({
          kind: "error",
          message: N_("Couldn't repost"),
          onRetry: () => void feed.toggleRepost(post),
        }),
    );

  if (feed.loading) {
    return (
      <div aria-busy="true" className="flex flex-col gap-8">
        <PostCard skeleton />
        <PostCard skeleton />
      </div>
    );
  }
  // A failed or empty feed centres its state in the room left in the column.
  if (feed.error) {
    return (
      <PageState className="md:mt-0">
        <ErrorState title={errorTitle} onRetry={() => void feed.reload()} />
      </PageState>
    );
  }
  if (feed.posts.length === 0) return <>{empty}</>;
  return (
    <>
      <ul
        ref={listRef}
        className="flex flex-col gap-8"
        data-testid={`${testId}-list`}
      >
        {feed.posts
          .filter(
            (post) =>
              !post.sponsored || !hiddenAds.has(post.sponsored.serve_id),
          )
          .map((post, index) => {
            const ad = post.sponsored;
            const click = () => reportAdClick(ad?.serve_id);
            return (
              <FeedRow
                key={ad?.serve_id ?? post.id}
                serveId={ad?.serve_id}
                className={
                  flashPostId === post.id
                    ? "rounded-card ring-1 ring-accent"
                    : ""
                }
              >
                <div className="bg-bg">
                  <PostCard
                    post={post}
                    flush
                    mediaPriority={index === 0 && testId === "feed"}
                    authorHref={`/dashboard/${post.designer.username}`}
                    storyRing={hasStoryRing(post.designer.username)}
                    onToggleLike={() => void like(post)}
                    onToggleSave={() => void save(post)}
                    onToggleRepost={() => void repost(post)}
                    onComment={() => {
                      click();
                      handlers.onComment(post);
                    }}
                    onShare={() => handlers.onShare(post)}
                    onOverflow={() =>
                      ad
                        ? setAdTarget({
                            serveId: ad.serve_id,
                            advertiser: ad.advertiser.display_name,
                          })
                        : handlers.onOverflow(post)
                    }
                    onRequest={
                      post.designer.username === account?.username
                        ? undefined
                        : () => {
                            click();
                            handlers.onRequest(post);
                          }
                    }
                    tryOnHref={`/dashboard/try-on/${post.id}`}
                    onOpen={() => {
                      click();
                      router.push(`/p/${post.id}`);
                    }}
                  />
                </div>
              </FeedRow>
            );
          })}
      </ul>
      {feed.loadingMore ? (
        // MI-6: skeleton ×2 while the next page is in flight.
        <div
          aria-busy="true"
          className="flex flex-col gap-6 pt-6"
          data-testid={`${testId}-loading-more`}
        >
          <PostCard skeleton />
          <PostCard skeleton />
        </div>
      ) : feed.loadMoreError ? (
        // A cursor page failed: offer an explicit retry (PR #103 review).
        <div
          role="status"
          className="flex items-center justify-center gap-3 py-6"
        >
          <span className="text-body text-text-2">
            {t("Couldn't load more posts.")}
          </span>
          <Button
            kind="secondary"
            size="sm"
            data-testid={`${testId}-load-more-retry`}
            onClick={() => void feed.loadMore(true)}
          >
            {t("Retry")}
          </Button>
        </div>
      ) : null}
      {feed.caughtUp && !hideEnd ? endSlot : null}
      <AdMenuSheet
        target={adTarget}
        onOpenChange={(open) => {
          if (!open) setAdTarget(null);
        }}
        onHidden={(serveId) =>
          setHiddenAds((prev) => new Set(prev).add(serveId))
        }
      />
    </>
  );
}
