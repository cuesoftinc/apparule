"use client";

// B1 — Feed (pages.md Part B + D-0, Figma "Feed · Following/For You"):
// Following · For You tabs, the story tray (D-1: rings open the story viewer
// modal, D-7), the 630px Feed Post column (MI-1/2/3/4/9, repost C43,
// Sponsored D77, caught-up MI-6 then Suggested Looks), the right column
// (freshness MI-11 + suggested designers MI-7) and the request stepper
// modal (MI-10). States: skeleton · empty · error · caught up.
import { useCallback, useMemo, useState } from "react";
import { useRouter } from "next/navigation";
import { Sparkles, Users } from "@/components/icons";
import { adKey, type Post, type StoryStop, type StoryTrayItem } from "@/models";
import { useAuth } from "@/auth/AuthContext";
import { useFeed } from "@/controllers/use-feed";
import { useStoryTray } from "@/controllers/use-story-tray";
import type { FeedTab } from "@/models/repositories/feed-repo";
import { CaughtUpDivider } from "@/components/ui/CaughtUpDivider";
import { EmptyState } from "@/components/ui/EmptyState";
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
import { PostOptionsSheet } from "./PostOptionsSheet";
import { useHidePost } from "./use-hide-post";
import { ShareSheet } from "./ShareSheet";
import { MeasureNudge } from "./MeasureNudge";
import { RequestStepperSheet } from "./RequestStepperSheet";
import { useVault } from "@/controllers/use-vault";
import { useMediaQuery } from "@/components/reels/use-media-query";
import { useT } from "@/i18n/I18nProvider";
import { N_ } from "@/i18n/marker";
import { TabList } from "@/components/ui/TabList";

const TABS = [
  { key: "following", label: N_("Following") },
  { key: "for_you", label: N_("For You") },
] as const;

/** `initialStory` opens that account's stories, as a shared story link does. */
export function FeedView({
  initialStory = null,
}: {
  initialStory?: string | null;
}) {
  const t = useT();
  const [tab, setTab] = useState<FeedTab>("following");
  const feed = useFeed("feed", undefined, tab);
  const hidePost = useHidePost();
  // Suggested Looks (below the caught-up divider): the For You ranking, asked for once the first Following page is in.
  const suggested = useFeed(
    "feed",
    undefined,
    "for_you",
    tab === "following" && !feed.loading,
  );
  // A look already in Following never repeats under Suggested Looks.
  const listed = new Set(feed.posts.map((p) => p.id));
  const suggestedLooks = {
    ...suggested,
    posts: suggested.posts.filter((p) => !listed.has(p.id)),
  };
  // The side column is not drawn under 1024, so it asks for nothing there.
  const wide = useMediaQuery("(min-width: 1024px)");
  const tray = useStoryTray();
  const { account } = useAuth();
  const router = useRouter();
  const chrome = useShellChrome();
  const creators = useCreators();
  const vault = useVault();
  const [requestPost, setRequestPost] = useState<Post | null>(null);
  const [optionsPost, setOptionsPost] = useState<Post | null>(null);
  const [unfollowTarget, setUnfollowTarget] = useState<UnfollowTarget | null>(
    null,
  );
  const [flashPostId, setFlashPostId] = useState<string | null>(null);
  // Comments open the in-app post modal (B2's IG desktop pattern) — never a
  // full navigation out to the public /p permalink (P1 UX pass).
  const [openPostId, setOpenPostId] = useState<string | null>(null);
  const [storyUser, setStoryUser] = useState<string | null>(initialStory);

  const unseenByName = useMemo(
    () =>
      new Map(
        tray.items
          .filter((i) => !i.sponsored)
          .map((i) => [i.account.username, i.unseen || i.has_live]),
      ),
    [tray.items],
  );
  const hasStoryRing = useCallback(
    (username: string) => unseenByName.get(username) === true,
    [unseenByName],
  );
  const followsSomeone = tray.items.some((i) => !i.own && !i.sponsored);

  // The viewer's order: live rings, own, then the rest (as the tray draws it).
  // A sponsored group is a stop keyed by its serve id, never by a username.
  const storyAccounts = useMemo((): StoryStop[] => {
    const others = tray.items.filter((i) => !i.own);
    const own = tray.items.filter((i) => i.own);
    return [
      ...others.filter((i) => i.has_live),
      ...own,
      ...others.filter((i) => !i.has_live),
    ].map((i) =>
      i.sponsored
        ? {
            ...i.sponsored.advertiser,
            username: adKey(i.sponsored.serve_id),
            ad: i.sponsored,
          }
        : i.account,
    );
  }, [tray.items]);

  const openStory = (item: StoryTrayItem) =>
    setStoryUser(
      item.sponsored ? adKey(item.sponsored.serve_id) : item.account.username,
    );

  // A-11: share is a two-option sheet — link only (the old behavior), or
  // link + my measurements for make-me-this-style requests. Body data
  // never rides a share by default; the second option is a deliberate
  // per-share choice.
  const [sharePost, setSharePost] = useState<Post | null>(null);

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
      <h2 className="px-card pb-3 pt-2 font-display text-body font-semibold text-text lg:px-0">
        {t("Suggested Looks")}
      </h2>
      <PostList
        feed={suggestedLooks}
        handlers={handlers}
        flashPostId={flashPostId}
        hasStoryRing={hasStoryRing}
        errorTitle={t("Couldn't load suggested looks")}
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
    <AppPage bleed>
      <div className="flex w-full flex-1 justify-center gap-16 pb-6 md:pb-0 lg:gap-8 xl:gap-16">
        <div className="flex w-full min-w-0 max-w-[630px] flex-col gap-4 max-lg:max-w-none md:gap-5">
          <h1 className="sr-only">{t("Home feed")}</h1>
          <PhoneHomeHeader
            onCreate={chrome.openCreate}
            unread={chrome.unread}
            messagesUnread={chrome.messagesUnread}
          />
          <TabList
            tabs={TABS}
            value={tab}
            onChange={setTab}
            label={t("Feed tabs")}
            className="gap-5 md:-mb-1"
          />
          <MeasureNudge
            loaded={!vault.loading && vault.error === null}
            measured={vault.sessions.some((s) => s.status === "complete")}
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
            errorTitle={t("Couldn't load your feed")}
            empty={
              tab === "for_you" ? (
                <PageState className="md:mt-0">
                  <EmptyState
                    context="feed"
                    title={t("Nothing to show yet")}
                    icon={Sparkles}
                    line={t(
                      "Looks from designers across Apparule show up here.",
                    )}
                    ctaLabel={t("Discover")}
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
                    title={t("Follow designers to fill your feed")}
                    line={t(
                      "Posts, Reels and looks from designers you follow show up here.",
                    )}
                    ctaLabel={t("Find Designers")}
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

        <div
          data-testid="feed-sidebar"
          className="hidden shrink-0 lg:block lg:w-80"
        >
          {wide ? (
            <FeedSidebar
              hideFreshness={feed.error !== null}
              onUnfollow={(username, unfollow) =>
                setUnfollowTarget({ username, unfollow })
              }
            />
          ) : null}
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
        onAdHidden={tray.removeAd}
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
        onSend={(p) => setSharePost(p)}
        onNotInterested={(p) => {
          hidePost(p.id);
          setOpenPostId((open) => (open === p.id ? null : open));
        }}
        onOpenChange={(open) => {
          if (!open) setOptionsPost(null);
        }}
        onCopied={flash}
        // The list reloads through the post-block step; an open post of the
        // blocked author closes with it.
        onBlocked={() => setOpenPostId(null)}
        // The list drops the post on its own; an open copy closes.
        onDeleted={() => setOpenPostId(null)}
      />
      <UnfollowConfirmSheet
        target={unfollowTarget}
        onOpenChange={(open) => {
          if (!open) setUnfollowTarget(null);
        }}
      />
      {/* C80 share sheet: send in the app first, then the link. */}
      <ShareSheet
        post={sharePost}
        onOpenChange={(open) => {
          if (!open) setSharePost(null);
        }}
        onCopied={flash}
      />
    </AppPage>
  );
}
