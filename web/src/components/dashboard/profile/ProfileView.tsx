"use client";

// B6 — Profiles (Figma file A, Web 03): your own profile and another
// account's, designer or shopper. A header bar, the Profile Header (avatar,
// Looks · Followers · Following, name, bio, designer line, two buttons), the
// Looks · Reels · Reposts · Tagged tabs over a tile grid, the followers and
// following dialog, and the tab states (loading, empty, error, private).
// Render-only over usePublicProfile and useProfileTiles.
import { useMemo, useState } from "react";
import { useRouter } from "next/navigation";
import clsx from "clsx";
import {
  Ban,
  Bell,
  Flag,
  Lock,
  Package,
  Ruler,
  Settings,
  Share2,
  Shirt,
  Image as ImageIcon,
  Wallet,
} from "@/components/icons";
import type { Post, ProfileTab, ProfileTileData } from "@/models";
import { useAuth } from "@/auth/AuthContext";
import {
  postTile,
  useHasShop,
  useProfileTiles,
  usePublicProfile,
} from "@/controllers/use-public-profile";
import { EmptyState } from "@/components/ui/EmptyState";
import { RoleBadges } from "@/components/ui/VerifiedBadge";
import { ErrorState } from "@/components/ui/ErrorState";
import {
  ProfileHeader,
  ProfileHeaderSkeleton,
  type ProfileAction,
} from "@/components/ui/ProfileHeader";
import { ProfileTabs } from "@/components/ui/ProfileTabs";
import {
  AppPage,
  BLEED_GUTTER,
  PageState,
} from "@/components/dashboard/page-scaffold";
import { PostDialog } from "../post/PostDialog";
import { RequestStepperSheet } from "../feed/RequestStepperSheet";
import { useShellChrome } from "../shell-chrome";
import {
  UnfollowConfirmSheet,
  type UnfollowTarget,
} from "../UnfollowConfirmSheet";
import { useToasts } from "../toast-context";
import { useCreateConversation } from "@/controllers/use-create-conversation";
import { FollowListDialog, type FollowListKind } from "./FollowListDialog";
import { ProfileBar } from "./ProfileBar";
import { ReviewsLink } from "../reviews/ReviewsDialog";
import { useIsBlocked } from "@/controllers/use-moderation";
import { useUnderReview } from "@/controllers/use-under-review";
import { UnderReviewBanner } from "./UnderReviewBanner";
import { PausedBanner } from "../safety/PausedBanner";
import { YouShortcuts, YouShortcutsSkeleton } from "./YouShortcuts";
import { ProfileGrid, type ProfileGridState } from "./ProfileGrid";
import { ProfileMenu, type ProfileMenuEntry } from "./ProfileMenu";
import { BlockDialog, type BlockTarget } from "../safety/BlockDialog";
import { ReportDialog } from "../safety/ReportDialog";
import { reelHref } from "@/lib/reel-links";
import { copyText } from "@/lib/copy-text";
import { useT } from "@/i18n/I18nProvider";
import { N_ } from "@/i18n/marker";
import { tNow } from "@/i18n/marker";
import { siteUrl } from "@/lib/site";

export function ProfileView({ username }: { username: string }) {
  const t = useT();
  const { account } = useAuth();
  const router = useRouter();
  const { openCreate } = useShellChrome();
  const { showToast } = useToasts();
  const {
    profile,
    posts,
    saved,
    loading,
    error,
    looksFailed,
    retry,
    refresh,
    toggleFollow,
    syncPost,
    looksMore,
    savedMore,
  } = usePublicProfile(username, account?.username === username);
  const chat = useCreateConversation();
  // Message opens the direct chat with this account, ready to type.
  const message = async () => {
    const to =
      profile?.kind === "designer"
        ? profile.designer.account_id
        : (profile?.account.id ?? username);
    const conversation = await chat.create([to]);
    if (conversation) router.push(`/dashboard/messages/${conversation.id}`);
    else showToast({ kind: "error", message: N_("Couldn't open the chat") });
  };
  const [tab, setTab] = useState<ProfileTab>("looks");
  const [dialog, setDialog] = useState<FollowListKind | null>(null);
  const [openPostId, setOpenPostId] = useState<string | null>(null);
  const [requestPost, setRequestPost] = useState<Post | null>(null);
  const [unfollowTarget, setUnfollowTarget] = useState<UnfollowTarget | null>(
    null,
  );
  const [reporting, setReporting] = useState(false);
  const [blocking, setBlocking] = useState(false);

  const self = profile?.viewer_is_self ?? account?.username === username;
  const blockedByMe = useIsBlocked(
    username,
    error === "not_found" && account !== null && !self,
  );
  const held = useUnderReview(self);
  const isPrivate = profile?.is_private === true && !self;
  const designer = profile?.kind === "designer" ? profile : null;
  // A shopper's own Looks tab lists what they saved.
  const looksAreSaved = profile?.kind === "user" && self;
  const looks: Post[] = looksAreSaved ? saved : posts;
  const hasShop = useHasShop(username, designer !== null);
  const tiles = useProfileTiles(username, tab, profile !== null && !isPrivate);

  const gridState: ProfileGridState = useMemo(() => {
    if (isPrivate) return { status: "private" };
    if (loading) return { status: "loading" };
    if (tab === "looks") {
      return looksFailed
        ? { status: "error" }
        : { status: "ready", tiles: looks.map((post) => postTile(post)) };
    }
    return tiles.state;
  }, [isPrivate, loading, tab, looks, looksFailed, tiles.state]);

  function openTile(tile: ProfileTileData) {
    if (tile.href) {
      window.open(tile.href, "_blank", "noopener,noreferrer");
      return;
    }
    if (tile.kind === "reel") {
      router.push(reelHref(tile.id));
      return;
    }
    setOpenPostId(tile.id);
  }

  async function shareProfile() {
    const url = `${siteUrl()}/u/${username}`;
    if (typeof navigator.share === "function") {
      try {
        await navigator.share({ url });
        return;
      } catch (reason) {
        // a dismissed share sheet is not an error
        if (reason instanceof DOMException && reason.name === "AbortError") {
          return;
        }
      }
    }
    try {
      await copyText(url);
      showToast({ kind: "success", message: N_("Link copied") });
    } catch {
      showToast({ kind: "error", message: N_("Couldn't copy the link") });
    }
  }

  function followAction(): ProfileAction | undefined {
    if (!designer || self) return undefined;
    const tilesLoading = tab !== "looks" && tiles.state.status === "loading";
    const following = designer.viewer_follows;
    return {
      label: following ? tNow("Following") : tNow("Follow"),
      tone: following || tilesLoading ? "soft" : "accent",
      disabled: loading || tilesLoading,
      onClick: () => {
        if (following) {
          setUnfollowTarget({ username, unfollow: toggleFollow });
          return;
        }
        void toggleFollow().catch(() =>
          showToast({
            kind: "error",
            message: tNow("Couldn’t follow {username}", { username: username }),
          }),
        );
      },
    };
  }

  const safetyTarget: BlockTarget | null = profile
    ? profile.kind === "designer"
      ? {
          username,
          name: profile.designer.display_name,
          location: profile.designer.location?.city ?? null,
          avatarUrl: profile.designer.avatar_url,
        }
      : {
          username,
          name: profile.account.display_name,
          avatarUrl: profile.account.avatar_url,
        }
    : null;

  // A blocked profile reads as unavailable both ways, so the page leaves.
  const onBlocked = () => {
    router.push("/dashboard");
  };

  const menu: ProfileMenuEntry[] = self
    ? [
        {
          label: N_("Measurement Vault"),
          icon: Ruler,
          onSelect: () => router.push("/dashboard/vault"),
        },
        {
          label: N_("Notifications"),
          icon: Bell,
          onSelect: () => router.push("/dashboard/notifications"),
        },
        {
          label: N_("Orders"),
          icon: Package,
          onSelect: () => router.push("/dashboard/orders"),
        },
        ...(designer
          ? [
              {
                label: N_("Earnings"),
                icon: Wallet,
                onSelect: () => router.push("/dashboard/earnings"),
              },
            ]
          : []),
        {
          label: N_("Settings"),
          icon: Settings,
          onSelect: () => router.push("/dashboard/settings"),
        },
      ]
    : [
        {
          label: N_("Share Profile"),
          icon: Share2,
          onSelect: () => void shareProfile(),
        },
        ...(designer && posts.length > 0
          ? [
              {
                label: N_("Request an Outfit"),
                icon: Shirt,
                onSelect: () => setRequestPost(posts[0]),
              },
            ]
          : []),
        ...(designer
          ? [
              {
                label: N_("Press Kit"),
                icon: ImageIcon,
                onSelect: () =>
                  router.push(
                    `/dashboard/designers/${encodeURIComponent(username)}/press-kit`,
                  ),
              },
            ]
          : []),
        {
          label: N_("Report Profile"),
          icon: Flag,
          onSelect: () => setReporting(true),
        },
        {
          label: tNow("Block @{username}", { username: username }),
          icon: Ban,
          destructive: true,
          onSelect: () => setBlocking(true),
        },
      ];

  // The desktop page scaffold: from 744 the profile uses the content column
  // (the header beside a 120 px avatar); the tabs and tile grid bleed to the
  // screen edge on iPad as on the phone.
  const shell = (children: React.ReactNode) => (
    <AppPage bleed>
      <ProfileBar
        handle={username}
        own={self}
        onCreate={openCreate}
        onBack={() =>
          window.history.length > 1 ? router.back() : router.push("/dashboard")
        }
        more={
          profile ? (
            <ProfileMenu
              title={self ? t("Your Profile") : `@${username}`}
              entries={menu}
            />
          ) : undefined
        }
      />
      {children}
    </AppPage>
  );

  if (error === "not_found" && blockedByMe.blocked) {
    return shell(
      <PageState>
        <EmptyState
          context="profile"
          icon={Lock}
          title={t("You blocked @{username}", { username })}
          line={t("Unblock them to see their profile and looks again.")}
          ctaLabel={t("Unblock")}
          onCta={() =>
            void blockedByMe.unblock().catch(() =>
              showToast({
                kind: "error",
                message: t("Couldn’t unblock @{username}. Try again.", {
                  username,
                }),
              }),
            )
          }
        />
      </PageState>,
    );
  }
  if (error === "not_found") {
    return shell(
      <PageState>
        <EmptyState
          context="profile"
          icon={Lock}
          title={t("This profile isn’t available")}
          line={t("It may have been removed or made private.")}
          ctaLabel={t("Back to Home")}
          onCta={() => router.push("/dashboard")}
        />
      </PageState>,
    );
  }
  if (error === "failed") {
    return shell(
      <PageState>
        <ErrorState
          master
          title={t("Couldn’t load this profile")}
          onRetry={retry}
        />
      </PageState>,
    );
  }

  const header = (() => {
    if (!profile) return <ProfileHeaderSkeleton />;
    if (profile.kind === "user") {
      const a = profile.account;
      return (
        <ProfileHeader
          name={a.display_name}
          badges={<RoleBadges person={{ ...a }} />}
          avatarSrc={a.avatar_url}
          ring={self ? "own-add" : "seen"}
          onAvatar={self ? openCreate : undefined}
          stats={[
            { label: N_("Looks"), figure: looksAreSaved ? saved.length : 0 },
            {
              label: N_("Followers"),
              figure: a.followers_count ?? 0,
              onClick: () => setDialog("followers"),
            },
            {
              label: N_("Following"),
              figure: a.following_count ?? 0,
              onClick: () => setDialog("following"),
            },
          ]}
          bio={a.bio || undefined}
          primary={
            self
              ? {
                  label: N_("Edit Profile"),
                  onClick: () => router.push("/dashboard/settings/profile"),
                }
              : undefined
          }
          secondary={
            self
              ? {
                  label: N_("Share Profile"),
                  onClick: () => void shareProfile(),
                }
              : {
                  label: N_("Message"),
                  onClick: () => void message(),
                }
          }
        />
      );
    }
    const d = profile.designer;
    const lead = posts.length
      ? Math.min(...posts.map((post) => post.turnaround_days))
      : null;
    const meta = [
      d.location?.city,
      "Made to Measure",
      lead !== null ? `Ready in ${lead} days` : null,
    ]
      .filter((part): part is string => Boolean(part))
      .join(" · ");
    return (
      <ProfileHeader
        name={d.display_name}
        badges={<RoleBadges person={d} />}
        avatarSrc={d.avatar_url}
        ring={self ? "own-add" : "seen"}
        onAvatar={self ? openCreate : undefined}
        stats={[
          {
            id: "looks",
            label: d.posts_count === 1 ? N_("Look") : N_("Looks"),
            figure: d.posts_count,
          },
          {
            label: N_("Followers"),
            figure: d.followers_count,
            onClick: () => setDialog("followers"),
          },
          {
            label: N_("Following"),
            figure: d.following_count,
            onClick: () => setDialog("following"),
          },
        ]}
        bio={d.bio || undefined}
        meta={self ? undefined : meta}
        primary={
          self
            ? {
                label: N_("Edit Profile"),
                onClick: () => router.push("/dashboard/settings/profile"),
              }
            : followAction()
        }
        secondary={
          self
            ? { label: N_("Share Profile"), onClick: () => void shareProfile() }
            : {
                label: N_("Message"),
                onClick: () => void message(),
              }
        }
      />
    );
  })();

  return (
    <>
      {shell(
        <>
          <div className={clsx("flex flex-col", BLEED_GUTTER)}>
            <div className="flex flex-col md:mt-6">{header}</div>
            {profile?.kind === "designer" ? (
              <ReviewsLink
                scope={{ kind: "designer", username }}
                designerName={profile.designer.username}
                className="mx-2 mb-1 w-fit md:-mx-3"
              />
            ) : null}
            {self ? <PausedBanner className="mx-4 mt-3 md:mx-0" /> : null}
            {self ? <UnderReviewBanner items={held} /> : null}
            {self ? (
              profile ? (
                <YouShortcuts
                  designer={Boolean(designer)}
                  onSaved={() => setTab("looks")}
                />
              ) : (
                <YouShortcutsSkeleton />
              )
            ) : null}
          </div>
          <ProfileTabs
            selected={tab}
            onSelect={setTab}
            showShop={hasShop}
            className="md:border-t md:border-border"
          />
          <ProfileGrid
            tab={tab}
            state={gridState}
            own={self}
            looksAreSaved={looksAreSaved}
            onOpen={openTile}
            onRetry={tab === "looks" ? retry : tiles.retry}
            more={
              tab !== "looks"
                ? tiles.more
                : looksAreSaved
                  ? savedMore
                  : looksMore
            }
          />
        </>,
      )}
      <FollowListDialog
        username={username}
        kind={dialog}
        own={self}
        onKindChange={setDialog}
        onClose={() => setDialog(null)}
        onUnfollow={setUnfollowTarget}
        onFollowChanged={() => void refresh()}
      />
      <PostDialog
        postId={openPostId}
        onOpenChange={(open) => {
          if (!open) {
            // Sync the grid tile(s) back on close — modal mutations live in
            // the modal's own usePost (PR #103 review).
            if (openPostId) void syncPost(openPostId);
            setOpenPostId(null);
          }
        }}
        onRequest={(post) => setRequestPost(post)}
      />
      <RequestStepperSheet
        post={requestPost}
        onOpenChange={(open) => {
          if (!open) setRequestPost(null);
        }}
      />
      {safetyTarget && !self ? (
        <>
          <ReportDialog
            open={reporting}
            onOpenChange={setReporting}
            subject={{ kind: "account", id: username }}
            blockTarget={safetyTarget}
            onBlocked={onBlocked}
          />
          <BlockDialog
            open={blocking}
            onOpenChange={setBlocking}
            target={safetyTarget}
            onBlocked={onBlocked}
          />
        </>
      ) : null}
      <UnfollowConfirmSheet
        target={unfollowTarget}
        onOpenChange={(open) => {
          if (!open) setUnfollowTarget(null);
        }}
      />
    </>
  );
}
