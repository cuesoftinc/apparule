"use client";

// An outlet's public press profile (GET /press/{username}): who they are, the
// outlet, and the Verified Press badge once staff have checked it.
import { PageHeader } from "@/components/dashboard/page-scaffold";
import Link from "next/link";
import { useRouter } from "next/navigation";
import { Avatar } from "@/components/ui/Avatar";
import { RoleBadges } from "@/components/ui/VerifiedBadge";
import { RowsSkeleton } from "@/components/dashboard/settings/PaneParts";
import { usePressPublicProfile } from "@/controllers/use-trade";
import { useT } from "@/i18n/I18nProvider";
import type { PressPublicProfile } from "@/models/entities/trade";
import { ErrorState } from "@/components/ui/ErrorState";

const webAddress = (value: string) => /^https?:\/\/[^\s/]+/i.test(value);

function Profile({ profile }: { profile: PressPublicProfile }) {
  const t = useT();
  const verified = profile.verification.status === "verified";
  const { person } = profile;
  return (
    <div
      className="flex flex-col gap-4 px-4 pb-6 pt-2"
      data-testid="press-profile"
    >
      <div className="flex items-center gap-3">
        <Avatar size={56} name={person.display_name} src={person.avatar_url} />
        <div className="flex min-w-0 flex-col gap-0.5">
          <span className="flex min-w-0 items-center gap-1.5">
            <Link
              href={`/dashboard/${encodeURIComponent(person.username)}`}
              className="min-w-0 cursor-pointer truncate font-display text-body-lg font-bold text-text hover:underline"
            >
              {person.display_name}
            </Link>
            {verified ? (
              <RoleBadges
                person={{ username: person.username, press_verified: true }}
              />
            ) : null}
          </span>
          <span className="truncate text-caption text-text-2">
            @{person.username}
          </span>
        </div>
      </div>
      <div className="flex flex-col gap-1">
        <h2 className="font-display text-body-lg font-bold text-text">
          {profile.outlet}
        </h2>
        {profile.job_title ? (
          <p className="text-body text-text-2">
            {t("Role: {role}", { role: profile.job_title })}
          </p>
        ) : null}
        {profile.country ? (
          <p className="text-body text-text-2">{profile.country}</p>
        ) : null}
        {profile.outlet_url && webAddress(profile.outlet_url) ? (
          <a
            href={profile.outlet_url}
            target="_blank"
            rel="noreferrer"
            data-testid="press-outlet-link"
            className="w-fit max-w-full cursor-pointer break-all text-body font-semibold text-accent-text hover:underline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-accent-start"
          >
            {profile.outlet_url}
          </a>
        ) : null}
      </div>
      {profile.bio ? (
        <p className="whitespace-pre-line break-words text-body text-text">
          {profile.bio}
        </p>
      ) : null}
      {!verified ? (
        <p role="status" className="text-caption text-text-2">
          {t("Staff have not verified this press account yet.")}
        </p>
      ) : null}
    </div>
  );
}

export function PressProfileScreen({ username }: { username: string }) {
  const t = useT();
  const router = useRouter();
  const { state, reload } = usePressPublicProfile(username);
  return (
    <section
      aria-label={t("Press Profile")}
      className="mx-auto flex min-w-0 max-w-[640px] flex-1 flex-col"
      data-testid="press-profile-screen"
    >
      <PageHeader
        title={t("Press Profile")}
        back={{ onBack: () => router.back() }}
      />
      {state.status === "loading" ? (
        <RowsSkeleton sections={[3]} />
      ) : state.status === "denied" ? (
        <p className="px-4 pt-2 text-body text-text-2">
          {t("This press profile isn’t available.")}
        </p>
      ) : state.status === "error" ? (
        <ErrorState fill title={t("pressLoadFailedTitle")} onRetry={reload} />
      ) : (
        <Profile profile={state.data} />
      )}
    </section>
  );
}
