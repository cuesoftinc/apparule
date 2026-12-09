"use client";

// B1 — Feed (pages.md Part B + D-0, Figma "Feed · Following/For You"):
// Following · For You tabs, the story tray (D-1: rings open the story viewer
// modal, D-7), the 630px Feed Post column (MI-1/2/3/4/9, repost C43,
// Sponsored D77, caught-up MI-6 then Suggested Looks), the right column
// (freshness MI-11 + suggested designers MI-7) and the request stepper
// modal (MI-10). States: skeleton · empty · error · caught up.
import { useCallback, useMemo, useState } from "react";
import { useRouter } from "next/navigation";
import { Sparkles, Users } from "lucide-react";
import type { Post, StoryTrayItem } from "@/models";
import { useAuth } from "@/auth/AuthContext";
import { useFeed } from "@/controllers/use-feed";
import { useStoryTray } from "@/controllers/use-story-tray";
import type { FeedTab } from "@/models/repositories/feed-repo";
import { Button } from "@/components/ui/Button";
import { CaughtUpDivider } from "@/components/ui/CaughtUpDivider";
import { EmptyState } from "@/components/ui/EmptyState";
import { FeedTabs } from "@/components/ui/FeedTabs";
import { Sheet } from "@/components/ui/Sheet";
import {
  UnfollowConfirmSheet,
  type UnfollowTarget,
} from "../UnfollowConfirmSheet";
import { PostDialog } from "../post/PostDialog";
import { AppPage, PageState } from "../page-scaffold";
import { PhoneHomeHeader } from "../PhoneChrome";
import { useShellChrome } from "../shell-chrome";
import { FeedSidebar } from "./FeedSidebar";
import { PostList } from "./PostList";
import { useCreators } from "@/components/create/CreatorsProvider";
import { StoryTray } from "./StoryTray";
import { StoryViewerDialog } from "./StoryViewerDialog";
import { measurementsShareText } from "../vault/measurements-share";
import {
  latestMeasurements,
  vaultRepo,
} from "@/models/repositories/vault-repo";
import { PostOptionsSheet } from "./PostOptionsSheet";
import { RequestStepperSheet } from "./RequestStepperSheet";
import { useToasts } from "../toast-context";
import { copyText } from "@/lib/copy-text";

const TABS = [
  { key: "following", label: "Following" },
  { key: "for_you", label: "For You" },
] as const;

export function FeedView() {
  const [tab, setTab] = useState<FeedTab>("following");
  const feed = useFeed("feed", undefined, tab);
  // Suggested Looks (below the caught-up divider): the For You ranking.
  const suggested = useFeed("feed", undefined, "for_you", tab === "following");
  // A look already in Following never repeats under Suggested Looks.
  const listed = new Set(feed.posts.map((p) => p.id));
  const suggestedLooks = {
    ...suggested,
    posts: suggested.posts.filter((p) => !listed.has(p.id)),
  };
  const tray = useStoryTray();
  const { account } = useAuth();
  const router = useRouter();
  const chrome = useShellChrome();
  const creators = useCreators();
  const { showToast } = useToasts();
  const [requestPost, setRequestPost] = useState<Post | null>(null);
  const [optionsPost, setOptionsPost] = useState<Post | null>(null);
  const [unfollowTarget, setUnfollowTarget] = useState<UnfollowTarget | null>(
    null,
  );
  const [flashPostId, setFlashPostId] = useState<string | null>(null);
  // Comments open the in-app post modal (B2's IG desktop pattern) — never a
  // full navigation out to the public /p permalink (P1 UX pass).
  const [openPostId, setOpenPostId] = useState<string | null>(null);
  const [storyUser, setStoryUser] = useState<string | null>(null);

  const unseenByName = useMemo(
    () =>
      new Map(
        tray.items.map((i) => [i.account.username, i.unseen || i.has_live]),
      ),
    [tray.items],
  );
  const hasStoryRing = useCallback(
    (username: string) => unseenByName.get(username) === true,
    [unseenByName],
  );
  const followsSomeone = tray.items.some((i) => !i.own);

  // The viewer's order: live rings, own, then the rest (as the tray draws it).
  const storyAccounts = useMemo(() => {
    const others = tray.items.filter((i) => !i.own);
    const own = tray.items.filter((i) => i.own);
    return [
      ...others.filter((i) => i.has_live),
      ...own,
      ...others.filter((i) => !i.has_live),
    ].map((i) => i.account);
  }, [tray.items]);

  const openStory = (item: StoryTrayItem) =>
    setStoryUser(item.account.username);

  // A-11: share is a two-option sheet — link only (the old behavior), or
  // link + my measurements for make-me-this-style requests. Body data
  // never rides a share by default; the second option is a deliberate
  // per-share choice.
  const [sharePost, setSharePost] = useState<Post | null>(null);

  const copyShareLink = async (post: Post, withMeasurements = false) => {
    let text = `${window.location.origin}/p/${post.id}`;
    if (withMeasurements) {
      try {
        const page = await vaultRepo.sessions();
        const latest = latestMeasurements(page.items);
        if (latest.length > 0)
          text = `${text}\n\n${measurementsShareText(latest)}`;
      } catch {
        // vault unavailable — share the link alone
      }
    }
    try {
      await copyText(text);
    } catch {
      // clipboard unavailable
    }
    showToast({
      kind: "neutral",
      message: withMeasurements ? "Link + measurements copied" : "Link copied",
    });
    setSharePost(null);
    flash(post.id);
  };

  /** MI-9: post flashes a 1px accent border 400ms on copy. */
  const flash = (postId: string) => {
    setFlashPostId(postId);
    setTimeout(() => setFlashPostId(null), 400);
  };

  const handlers = {
    onComment: (post: Post) => setOpenPostId(post.id),
    onShare: (post: Post) => setSharePost(post),
    onOverflow: (post: Post) => setOptionsPost(post),
    onRequest: (post: Post) => setRequestPost(post),
  };

  const caughtUp = (
    <>
      <CaughtUpDivider />
      <h2 className="px-4 pb-3 pt-2 font-display text-body font-semibold text-text">
        Suggested Looks
      </h2>
      <PostList
        feed={suggestedLooks}
        handlers={handlers}
        flashPostId={flashPostId}
        hasStoryRing={hasStoryRing}
        errorTitle="Couldn't load suggested looks"
        testId="suggested"
        empty={null}
        hideEnd
      />
    </>
  );

  return (
    // Figma body: 630px feed column + 64px gap + 320px side column, centred
    // in the scaffold's content column. The side column shows from 1024
    // (lg), where the feed narrows to 520 beside it with a 32 px gap; under
    // 1024 the feed column stands alone, as on Instagram.
    <AppPage>
      <div className="flex w-full flex-1 justify-center gap-16 pb-6 md:pb-0 lg:gap-8 xl:gap-16">
        <div className="flex w-full min-w-0 max-w-[630px] flex-col gap-3">
          <h1 className="sr-only">Home feed</h1>
          <PhoneHomeHeader
            onCreate={chrome.openCreate}
            unread={chrome.unread}
          />
          <FeedTabs
            tabs={TABS}
            value={tab}
            onChange={setTab}
            label="Feed tabs"
            className="md:-mb-1"
          />
          <StoryTray
            viewer={{
              display_name: account?.display_name ?? "You",
              avatar_url: account?.avatar_url ?? null,
            }}
            items={tray.items}
            loading={tray.loading}
            error={tray.error || feed.error !== null}
            onOpen={openStory}
            onOpenOwn={(hasStory) => {
              if (hasStory && account) setStoryUser(account.username);
              else creators.openStory();
            }}
          />

          <PostList
            feed={feed}
            handlers={handlers}
            flashPostId={flashPostId}
            hasStoryRing={hasStoryRing}
            errorTitle="Couldn't load your feed"
            empty={
              tab === "for_you" ? (
                <PageState className="md:mt-0">
                  <EmptyState
                    context="feed"
                    title="Nothing to show yet"
                    icon={Sparkles}
                    line="Looks from designers across Apparule show up here."
                    ctaLabel="Discover"
                    tonal
                    onCta={() => router.push("/dashboard/explore")}
                  />
                </PageState>
              ) : followsSomeone ? (
                caughtUp
              ) : (
                <PageState className="md:mt-0">
                  <EmptyState
                    context="feed"
                    title="Follow designers to fill your feed"
                    line="Posts, Reels and looks from designers you follow show up here."
                    ctaLabel="Find Designers"
                    icon={Users}
                    tonal
                    onCta={() => router.push("/dashboard/explore")}
                  />
                </PageState>
              )
            }
            endSlot={tab === "following" ? caughtUp : <CaughtUpDivider />}
          />
        </div>

        <div data-testid="feed-sidebar" className="hidden shrink-0 lg:block">
          <FeedSidebar
            hideFreshness={feed.error !== null}
            onUnfollow={(username, unfollow) =>
              setUnfollowTarget({ username, unfollow })
            }
          />
        </div>
      </div>

      <StoryViewerDialog
        username={storyUser}
        accounts={storyAccounts}
        ownUsername={account?.username ?? null}
        onNavigate={setStoryUser}
        onClose={() => setStoryUser(null)}
        onAccountSeen={tray.markAccountSeen}
        onOpenLook={(postId) => {
          setStoryUser(null);
          setOpenPostId(postId);
        }}
        onDeleted={() => void tray.reload()}
      />

      <PostDialog
        postId={openPostId}
        onOpenChange={(open) => {
          if (!open) {
            // Modal mutations live in PostDetailView's own usePost — sync
            // the rendered feed item back on close (PR #102 review).
            if (openPostId) void feed.syncPost(openPostId);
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
        onCopied={flash}
        // The list reloads through the post-block step; an open post of the
        // blocked author closes with it.
        onBlocked={() => setOpenPostId(null)}
      />
      <UnfollowConfirmSheet
        target={unfollowTarget}
        onOpenChange={(open) => {
          if (!open) setUnfollowTarget(null);
        }}
      />
      {/* A-11 share sheet: link only, or link + measurements (opt-in). */}
      <Sheet
        open={sharePost !== null}
        onOpenChange={(open) => {
          if (!open) setSharePost(null);
        }}
        title="Share This Outfit"
      >
        {sharePost ? (
          <div className="flex flex-col gap-3">
            <Button
              kind="quiet"
              data-testid="share-link-only"
              onClick={() => void copyShareLink(sharePost)}
            >
              Copy Link
            </Button>
            <Button
              kind="quiet"
              data-testid="share-link-with-measurements"
              onClick={() => void copyShareLink(sharePost, true)}
            >
              Copy Link + My Measurements
            </Button>
            <p className="text-caption text-text-2">
              Adding measurements shares your latest tape values as text — handy
              when asking a tailor to make you this style.
            </p>
          </div>
        ) : null}
      </Sheet>
    </AppPage>
  );
}
