"use client";

// B1 right column — Figma "Side Column" (320 px): Freshness Card (MI-11:
// "Your Measurements · Measured Nd ago · Retake") and "Suggested Designers"
// with See All and Person Rows (Follow, MI-7). Hidden below xl by the feed.
import Link from "next/link";
import { useRouter } from "next/navigation";
import { ChevronRight } from "@/components/icons";
import { formatAgoPhrase } from "@/lib/format";
import { useVault } from "@/controllers/use-vault";
import { useSuggestions } from "@/controllers/use-suggestions";
import { useAuth } from "@/auth/AuthContext";
import { Avatar, freshnessRing } from "@/components/ui/Avatar";
import { Skeleton } from "@/components/ui/Skeleton";
import { UserRow } from "@/components/ui/UserRow";
import { useToasts } from "../toast-context";
import { useT } from "@/i18n/I18nProvider";
import { tNow } from "@/i18n/marker";

export function FeedSidebar({
  onUnfollow,
  hideFreshness = false,
}: {
  /** Unfollow goes through the view's confirm sheet (MI-7). */
  onUnfollow: (username: string, unfollow: () => Promise<void>) => void;
  /** The feed failed to load: the card steps aside (Figma error frame). */
  hideFreshness?: boolean;
}) {
  const t = useT();
  const { account } = useAuth();
  const router = useRouter();
  const vault = useVault();
  const suggestions = useSuggestions();
  const { showToast } = useToasts();

  const latestComplete = vault.sessions.find((s) => s.status === "complete");

  // Figma Loading: the whole column is skeleton rows, no card or heading.
  if (suggestions.loading) {
    return (
      <aside
        aria-label={t("Your measurements and suggestions")}
        aria-busy="true"
        className="flex w-80 flex-col gap-4 pt-3"
      >
        {Array.from({ length: 4 }, (_, i) => (
          <div key={i} className="flex h-16 items-center gap-3 px-1">
            <Skeleton kind="avatar" className="size-10" />
            <div className="flex flex-1 flex-col gap-1.5">
              <Skeleton kind="line" className="h-2.5! w-full rounded-pill" />
              <Skeleton kind="line" className="h-2.5! w-24! rounded-pill" />
            </div>
          </div>
        ))}
      </aside>
    );
  }

  return (
    <aside
      aria-label={t("Your measurements and suggestions")}
      className="flex w-80 flex-col gap-4 pt-3"
    >
      {hideFreshness ? null : (
        <section
          aria-label={t("Measurement freshness")}
          className="flex min-h-[74px] items-center gap-3 rounded-card border border-border px-page py-3"
        >
          {vault.loading ? (
            <Skeleton kind="avatar" className="size-10" />
          ) : (
            <>
              <Link
                href="/dashboard/measure"
                aria-label={t("Open your measurement vault")}
                className="shrink-0"
              >
                <Avatar
                  size={40}
                  name={account?.display_name ?? "You"}
                  src={account?.avatar_url}
                  ring={freshnessRing(vault.freshness)}
                />
              </Link>
              <div className="min-w-0 flex-1">
                <p className="truncate font-display text-body font-semibold text-text">
                  {t("Your Measurements")}
                </p>
                <p className="truncate text-micro text-text-2">
                  {latestComplete
                    ? t("Measured {ago}", {
                        ago: formatAgoPhrase(latestComplete.created_at),
                      })
                    : t("No measurements yet")}
                </p>
              </div>
              <Link
                href="/dashboard/measure"
                className="rounded-card px-2 py-1 font-display text-body font-bold text-accent-text transition-colors duration-120 ease-standard hover:bg-hover active:bg-pressed motion-reduce:transition-none"
              >
                {latestComplete ? t("Retake") : t("Measure")}
              </Link>
            </>
          )}
        </section>
      )}

      <section
        aria-label={t("Suggested designers")}
        className="flex flex-col gap-4"
      >
        <header className="flex h-12 items-center justify-between ps-1 pe-2">
          <h2 className="font-display text-body font-semibold text-text">
            {t("Suggested Designers")}
          </h2>
          <Link
            href="/dashboard/explore"
            className="flex items-center gap-0.5 rounded-card px-1 text-micro text-text-2 transition-colors duration-120 ease-standard hover:bg-hover hover:text-text active:bg-pressed motion-reduce:transition-none"
          >
            {t("See All")}
            <ChevronRight size={16} aria-hidden />
          </Link>
        </header>
        {suggestions.rows.length === 0 ? (
          <p className="text-caption text-text-2">
            {t("You follow everyone we know — explore for more.")}
          </p>
        ) : (
          <ul className="flex flex-col gap-4">
            {suggestions.rows.slice(0, 3).map((row) => (
              <li key={row.username}>
                <UserRow
                  username={row.username}
                  name={row.display_name}
                  meta={row.meta ?? undefined}
                  avatarUrl={row.avatar_url}
                  avatarSize={40}
                  className="h-16 px-1 py-0"
                  trailing={row.viewer_follows ? "following" : "follow"}
                  onFollow={() =>
                    suggestions.toggleFollow(row).catch(() =>
                      showToast({
                        kind: "error",
                        message: tNow("Couldn't follow {username}", {
                          username: row.username,
                        }),
                        onRetry: () => void suggestions.toggleFollow(row),
                      }),
                    )
                  }
                  onFollowingTap={() =>
                    onUnfollow(row.username, () =>
                      suggestions.toggleFollow(row),
                    )
                  }
                  onOpen={() => router.push(`/dashboard/${row.username}`)}
                />
              </li>
            ))}
          </ul>
        )}
      </section>
    </aside>
  );
}
