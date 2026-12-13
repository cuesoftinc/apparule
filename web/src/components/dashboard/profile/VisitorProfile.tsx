"use client";

// A profile as a signed-out visitor reads it, from a shared /u/{username}
// link: the Profile Header (picture, name, bio, counts) and the Looks grid,
// exactly what GET /profiles/{username} gives a reader with no session. A
// private account shows its header and the private state; an account the API
// hides is unavailable. Following and messaging need an account, so the one
// action is Sign In to Follow; a look opens its public permalink.
import { useRouter } from "next/navigation";
import { Lock } from "@/components/icons";
import { usePublicProfile, postTile } from "@/controllers/use-public-profile";
import {
  AppPage,
  BLEED_GUTTER,
  PageState,
} from "@/components/dashboard/page-scaffold";
import { EmptyState } from "@/components/ui/EmptyState";
import { ErrorState } from "@/components/ui/ErrorState";
import {
  ProfileHeader,
  ProfileHeaderSkeleton,
} from "@/components/ui/ProfileHeader";
import { RoleBadges } from "@/components/ui/VerifiedBadge";
import { useT } from "@/i18n/I18nProvider";
import { N_ } from "@/i18n/marker";
import { ProfileGrid, type ProfileGridState } from "./ProfileGrid";

export function VisitorProfile({ username }: { username: string }) {
  const t = useT();
  const router = useRouter();
  const { profile, posts, loading, error, looksFailed, retry, looksMore } =
    usePublicProfile(username);

  if (error === "not_found") {
    return (
      <PageState>
        <EmptyState
          context="profile"
          icon={Lock}
          title={t("This profile isn’t available")}
          line={t("It may have been removed or made private.")}
          ctaLabel={t("Back to Home")}
          onCta={() => router.push("/")}
        />
      </PageState>
    );
  }
  if (error === "failed") {
    return (
      <PageState>
        <ErrorState
          master
          title={t("Couldn’t load this profile")}
          onRetry={retry}
        />
      </PageState>
    );
  }

  const isPrivate = profile?.is_private === true;
  const signIn = {
    label: N_("Sign In to Follow"),
    onClick: () => router.push("/signin"),
  };

  const header = (() => {
    if (!profile) return <ProfileHeaderSkeleton />;
    if (profile.kind === "user") {
      const a = profile.account;
      return (
        <ProfileHeader
          name={a.display_name}
          badges={<RoleBadges person={{ ...a }} />}
          avatarSrc={a.avatar_url}
          ring="seen"
          stats={[
            { label: N_("Looks"), figure: a.posts_count ?? 0 },
            { label: N_("Followers"), figure: a.followers_count ?? 0 },
            { label: N_("Following"), figure: a.following_count ?? 0 },
          ]}
          bio={a.bio || undefined}
        />
      );
    }
    const d = profile.designer;
    return (
      <ProfileHeader
        name={d.display_name}
        badges={<RoleBadges person={d} />}
        avatarSrc={d.avatar_url}
        ring="seen"
        stats={[
          {
            id: "looks",
            label: d.posts_count === 1 ? N_("Look") : N_("Looks"),
            figure: d.posts_count,
          },
          { label: N_("Followers"), figure: d.followers_count },
          { label: N_("Following"), figure: d.following_count },
        ]}
        bio={d.bio || undefined}
        meta={d.location?.city || undefined}
        metaIcon="pin"
        primary={signIn}
      />
    );
  })();

  const gridState: ProfileGridState = isPrivate
    ? { status: "private" }
    : loading
      ? { status: "loading" }
      : looksFailed
        ? { status: "error" }
        : { status: "ready", tiles: posts.map((post) => postTile(post)) };

  return (
    <AppPage bleed>
      <h1 className="sr-only">@{username}</h1>
      <div className={BLEED_GUTTER}>{header}</div>
      <ProfileGrid
        tab="looks"
        state={gridState}
        own={false}
        onOpen={(tile) => router.push(`/p/${tile.id}`)}
        onRetry={retry}
        more={looksMore}
      />
    </AppPage>
  );
}
