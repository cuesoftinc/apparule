"use client";

// B6 — Profiles (Figma file A, Web 03): your own profile and another
// account's, designer or shopper. A header bar, the Profile Header (avatar,
// Looks · Followers · Following, name, bio, designer line, two buttons), the
// Looks · Reels · Reposts · Tagged tabs over a tile grid, the followers and
// following dialog, and the tab states (loading, empty, error, private).
// Render-only over usePublicProfile and useProfileTiles.
import { useMemo, useState } from "react";
import { useRouter } from "next/navigation";
import {
  Bell,
  Lock,
  Package,
  Ruler,
  Settings,
  Share2,
  Shirt,
  Wallet,
} from "lucide-react";
import type { Post, ProfileTab, ProfileTileData } from "@/models";
import { useAuth } from "@/auth/AuthContext";
import {
  postTile,
  useProfileTiles,
  usePublicProfile,
} from "@/controllers/use-public-profile";
import { EmptyState } from "@/components/ui/EmptyState";
import { ErrorState } from "@/components/ui/ErrorState";
import {
  ProfileHeader,
  ProfileHeaderSkeleton,
  type ProfileAction,
} from "@/components/ui/ProfileHeader";
import { ProfileTabs } from "@/components/ui/ProfileTabs";
import { Sheet } from "@/components/ui/Sheet";
import { PostDetailView } from "../post/PostDetailView";
import { RequestStepperSheet } from "../feed/RequestStepperSheet";
import { useShellChrome } from "../shell-chrome";
import {
  UnfollowConfirmSheet,
  type UnfollowTarget,
} from "../UnfollowConfirmSheet";
import { useToasts } from "../toast-context";
import { FollowListDialog, type FollowListKind } from "./FollowListDialog";
import { ProfileBar } from "./ProfileBar";
import { ProfileGrid, type ProfileGridState } from "./ProfileGrid";
import { ProfileMenuSheet, type ProfileMenuEntry } from "./ProfileMenuSheet";

export function ProfileView({ username }: { username: string }) {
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
  } = usePublicProfile(username);
  const [tab, setTab] = useState<ProfileTab>("looks");
  const [dialog, setDialog] = useState<FollowListKind | null>(null);
  const [menuOpen, setMenuOpen] = useState(false);
  const [openPostId, setOpenPostId] = useState<string | null>(null);
  const [requestPost, setRequestPost] = useState<Post | null>(null);
  const [unfollowTarget, setUnfollowTarget] = useState<UnfollowTarget | null>(
    null,
  );

  const self = profile?.viewer_is_self ?? account?.username === username;
  const isPrivate = profile?.is_private === true && !self;
  const designer = profile?.kind === "designer" ? profile : null;
  // A shopper's own Looks tab lists what they saved.
  const looksAreSaved = profile?.kind === "user" && self;
  const looks: Post[] = looksAreSaved ? saved : posts;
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
    if (tile.kind === "reel") {
      router.push("/dashboard/reels");
      return;
    }
    setOpenPostId(tile.id);
  }

  async function shareProfile() {
    const url = `${window.location.origin}/dashboard/${username}`;
    try {
      if (typeof navigator.share === "function") {
        await navigator.share({ url });
        return;
      }
      await navigator.clipboard.writeText(url);
      showToast({ message: "Link copied" });
    } catch {
      // a dismissed share sheet is not an error
    }
  }

  function followAction(): ProfileAction | undefined {
    if (!designer || self) return undefined;
    const tilesLoading = tab !== "looks" && tiles.state.status === "loading";
    const following = designer.viewer_follows;
    return {
      label: following ? "Following" : "Follow",
      tone: following || tilesLoading ? "soft" : "accent",
      disabled: loading || tilesLoading,
      onClick: () => {
        if (following) {
          setUnfollowTarget({ username, unfollow: toggleFollow });
          return;
        }
        void toggleFollow().catch(() =>
          showToast({ kind: "error", message: `Couldn’t follow ${username}` }),
        );
      },
    };
  }

  const menu: ProfileMenuEntry[] = self
    ? [
        {
          label: "Measurement Vault",
          icon: Ruler,
          onSelect: () => router.push("/dashboard/vault"),
        },
        {
          label: "Notifications",
          icon: Bell,
          onSelect: () => router.push("/dashboard/notifications"),
        },
        {
          label: "Orders",
          icon: Package,
          onSelect: () => router.push("/dashboard/orders"),
        },
        ...(designer
          ? [
              {
                label: "Earnings",
                icon: Wallet,
                onSelect: () => router.push("/dashboard/earnings"),
              },
            ]
          : []),
        {
          label: "Settings",
          icon: Settings,
          onSelect: () => router.push("/dashboard/settings"),
        },
      ]
    : [
        {
          label: "Share Profile",
          icon: Share2,
          onSelect: () => void shareProfile(),
        },
        ...(designer && posts.length > 0
          ? [
              {
                label: "Request an Outfit",
                icon: Shirt,
                onSelect: () => setRequestPost(posts[0]),
              },
            ]
          : []),
      ];

  const shell = (children: React.ReactNode) => (
    <div className="mx-auto flex min-h-[calc(100dvh-6rem)] w-full max-w-[760px] flex-col md:min-h-screen min-[1264px]:max-w-[935px]">
      <ProfileBar
        handle={username}
        own={self}
        onCreate={openCreate}
        onBack={() =>
          window.history.length > 1 ? router.back() : router.push("/dashboard")
        }
        onMore={profile ? () => setMenuOpen(true) : undefined}
      />
      {children}
    </div>
  );

  if (error === "not_found") {
    return shell(
      <div className="flex flex-1 items-center justify-center">
        <EmptyState
          context="profile"
          icon={Lock}
          title="This profile isn’t available"
          line="It may have been removed or made private."
          ctaLabel="Back"
          onCta={() => router.push("/dashboard")}
        />
      </div>,
    );
  }
  if (error === "failed") {
    return shell(
      <div className="flex flex-1 items-center justify-center">
        <ErrorState title="Couldn’t load this profile" onRetry={retry} />
      </div>,
    );
  }

  const header = (() => {
    if (!profile) return <ProfileHeaderSkeleton />;
    if (profile.kind === "user") {
      const a = profile.account;
      return (
        <ProfileHeader
          name={a.display_name}
          avatarSrc={a.avatar_url}
          ring={self ? "own-add" : "seen"}
          onAvatar={self ? openCreate : undefined}
          stats={[
            { label: "Looks", figure: looksAreSaved ? saved.length : 0 },
            {
              label: "Followers",
              figure: a.followers_count ?? 0,
              onClick: () => setDialog("followers"),
            },
            {
              label: "Following",
              figure: a.following_count ?? 0,
              onClick: () => setDialog("following"),
            },
          ]}
          bio={a.bio || undefined}
          primary={
            self
              ? {
                  label: "Edit Profile",
                  onClick: () => router.push("/dashboard/settings/profile"),
                }
              : undefined
          }
          secondary={
            self
              ? { label: "Share Profile", onClick: () => void shareProfile() }
              : {
                  label: "Message",
                  onClick: () =>
                    router.push(`/dashboard/messages?with=${username}`),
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
        avatarSrc={d.avatar_url}
        ring={self ? "own-add" : "unseen"}
        onAvatar={self ? openCreate : undefined}
        stats={[
          { label: "Looks", figure: d.posts_count },
          {
            label: "Followers",
            figure: d.followers_count,
            onClick: () => setDialog("followers"),
          },
          {
            label: "Following",
            figure: d.following_count,
            onClick: () => setDialog("following"),
          },
        ]}
        bio={d.bio || undefined}
        meta={self ? undefined : meta}
        primary={
          self
            ? {
                label: "Edit Profile",
                onClick: () => router.push("/dashboard/settings/profile"),
              }
            : followAction()
        }
        secondary={
          self
            ? { label: "Share Profile", onClick: () => void shareProfile() }
            : {
                label: "Message",
                onClick: () =>
                  router.push(`/dashboard/messages?with=${username}`),
              }
        }
      />
    );
  })();

  return (
    <>
      {shell(
        <>
          {header}
          <ProfileTabs selected={tab} onSelect={setTab} />
          <ProfileGrid
            tab={tab}
            state={gridState}
            own={self}
            looksAreSaved={looksAreSaved}
            onOpen={openTile}
            onRetry={tab === "looks" ? retry : tiles.retry}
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
      <ProfileMenuSheet
        open={menuOpen}
        title={self ? "Your Profile" : `@${username}`}
        entries={menu}
        onClose={() => setMenuOpen(false)}
      />
      <Sheet
        open={openPostId !== null}
        onOpenChange={(open) => {
          if (!open) {
            // Sync the grid tile(s) back on close — modal mutations live in
            // the modal's own usePost (PR #103 review).
            if (openPostId) void syncPost(openPostId);
            setOpenPostId(null);
          }
        }}
        title="Post"
        size="wide"
      >
        {openPostId ? (
          <PostDetailView
            postId={openPostId}
            onRequest={(post) => setRequestPost(post)}
          />
        ) : null}
      </Sheet>
      <RequestStepperSheet
        post={requestPost}
        onOpenChange={(open) => {
          if (!open) setRequestPost(null);
        }}
      />
      <UnfollowConfirmSheet
        target={unfollowTarget}
        onOpenChange={(open) => {
          if (!open) setUnfollowTarget(null);
        }}
      />
    </>
  );
}
