"use client";

// Event Attendees (LV8): the guest list, Going or Interested, with a search
// field and a role filter. The host reads it all; a guest reads names and
// avatars when the host turned the list on.
import { PageHeader } from "@/components/dashboard/page-scaffold";
import { IconButton } from "@/components/ui/IconButton";
import { Button } from "@/components/ui/Button";
import { BareInput } from "@/components/ui/Input";
import { Lock, Search, SlidersHorizontal, Users } from "@/components/icons";
import { useMemo, useState } from "react";
import { AdsStateMessage } from "@/components/ads/AdsStateMessage";
import { Chip } from "@/components/ui/Chip";
import { PagedFooter } from "@/components/ui/PagedFooter";
import { useToasts } from "@/components/dashboard/toast-context";
import { ListRow } from "@/components/ui/ListRow";
import { Avatar } from "@/components/ui/Avatar";
import { Skeleton, SkeletonBlock } from "@/components/ui/Skeleton";
import { useAttendees, useEvent } from "@/controllers/use-events";
import { formatCount } from "@/lib/format";
import type { Attendee, RsvpState } from "@/models/entities/live";
import { LiveColumn } from "./live-parts";
import { copyText } from "@/lib/copy-text";
import { SearchClearButton } from "@/components/ui/SearchClearButton";
import { useT } from "@/i18n/I18nProvider";
import { N_ } from "@/i18n/marker";
import { tNow } from "@/i18n/marker";
import { siteUrl } from "@/lib/site";

type Role = "all" | "designers" | "shoppers";

const ROLES: { key: Role; label: string }[] = [
  { key: "all", label: N_("Everyone") },
  { key: "designers", label: N_("Designers") },
  { key: "shoppers", label: N_("Shoppers") },
];

function Skeletons({ count = 8 }: { count?: number }) {
  return (
    <ul aria-hidden data-testid="attendees-skeleton" className="mt-4">
      {Array.from({ length: count }, (_, i) => (
        <li key={i} className="flex items-center gap-3 py-2.5">
          <Skeleton kind="avatar" />
          <div className="flex flex-1 flex-col gap-2">
            <SkeletonBlock className="h-2.5 rounded-pill" />
            <SkeletonBlock className="h-2 w-[56px] rounded-pill" />
          </div>
        </li>
      ))}
    </ul>
  );
}

function Row({
  attendee,
  onFollow,
  canFollow,
}: {
  attendee: Attendee;
  onFollow: (username: string) => void;
  /** Only the host's list knows who the host follows. */
  canFollow: boolean;
}) {
  const t = useT();
  const { account } = attendee;
  const role = account.is_designer ? tNow("Designer") : tNow("Shopper");
  return (
    <ListRow
      as="li"
      data-testid="attendee-row"
      leading={
        <Avatar
          size={44}
          name={account.display_name}
          src={account.avatar_url}
        />
      }
      title={account.display_name}
      meta={[attendee.city, role].filter(Boolean).join(" · ")}
      trailing={
        canFollow && account.is_designer && !attendee.followed ? (
          <Button
            kind="secondary"
            size="sm"
            type="button"
            aria-label={t("Follow {displayName}", {
              displayName: account.display_name,
            })}
            onClick={() => onFollow(account.username)}
            className=""
          >
            {t("Follow")}
          </Button>
        ) : null
      }
    />
  );
}

export function AttendeesScreen({ id }: { id: string }) {
  const t = useT();
  const [tab, setTab] = useState<RsvpState>("going");
  const [query, setQuery] = useState("");
  const [role, setRole] = useState<Role>("all");
  const [filtersOpen, setFiltersOpen] = useState(false);
  const event = useEvent(id);
  const list = useAttendees(id, tab);
  const { showToast } = useToasts();
  const ev = event.state.status === "ready" ? event.state.data : null;

  const rows = useMemo(() => {
    if (list.state.status !== "ready") return [];
    const q = query.trim().toLowerCase();
    return list.state.data.filter(
      (a) =>
        (role === "all" ||
          (role === "designers") === Boolean(a.account.is_designer)) &&
        (q === "" ||
          a.account.display_name.toLowerCase().includes(q) ||
          (a.city ?? "").toLowerCase().includes(q)),
    );
  }, [list.state, query, role]);

  const share = async () => {
    const url = `${siteUrl()}${ev?.share_url ?? `/e/${id}`}`;
    try {
      await copyText(url);
      showToast({ kind: "success", message: N_("Link copied") });
    } catch {
      showToast({ kind: "error", message: N_("Couldn't copy the link") });
    }
  };

  const state = list.state;
  const empty = state.status === "ready" && state.data.length === 0;
  return (
    <LiveColumn testId="attendees" state={empty ? "empty" : state.status}>
      <PageHeader
        title={t("Attendees")}
        back={{
          href: `/dashboard/events/${id}`,
          label: t("Back to the event"),
        }}
      />
      {state.status === "denied" ? (
        <AdsStateMessage
          bodyClassName="max-w-[280px]"
          kind="denied"
          icon={Lock}
          className="my-auto"
          title={t("This event isn't available")}
          body={t("Only the host and guests of this event see the guest list.")}
          actionLabel={t("Browse Events")}
          actionHref="/dashboard/events"
        />
      ) : (
        <>
          <div
            role="group"
            aria-label={t("Guest list")}
            className="mt-1 flex gap-2"
          >
            <Chip
              label={
                ev
                  ? t("Going {count}", { count: formatCount(ev.going_count) })
                  : t("Going")
              }
              kind={tab === "going" ? "selected" : "default"}
              onClick={() => setTab("going")}
            />
            <Chip
              label={
                ev
                  ? t("Interested {count}", {
                      count: formatCount(ev.interested_count),
                    })
                  : t("Interested")
              }
              kind={tab === "interested" ? "selected" : "default"}
              onClick={() => setTab("interested")}
            />
          </div>
          {state.status === "ready" && !empty ? (
            <div className="mt-3 flex h-11 items-center gap-2 rounded-card bg-raised ps-3 pe-1 focus-within:outline focus-within:outline-2 focus-within:outline-offset-2 focus-within:outline-accent">
              <Search size={18} className="shrink-0 text-text-2" aria-hidden />
              <BareInput
                type="text"
                role="searchbox"
                aria-label={t("Search attendees")}
                placeholder={t("Search attendees")}
                value={query}
                onChange={(e) => setQuery(e.target.value)}
                autoComplete="off"
                enterKeyHint="search"
                className="h-full min-w-0 flex-1 bg-transparent text-body-lg text-text outline-none placeholder:text-text-2"
              />
              {query.length > 0 ? (
                <SearchClearButton size={18} onClear={() => setQuery("")} />
              ) : null}
              <IconButton
                size="sm"
                type="button"
                aria-label={t("Filter attendees")}
                aria-expanded={filtersOpen}
                onClick={() => setFiltersOpen((v) => !v)}
                tone={filtersOpen || role !== "all" ? "tint" : "default"}
              >
                <SlidersHorizontal size={18} aria-hidden />
              </IconButton>
            </div>
          ) : null}
          {filtersOpen && state.status === "ready" && !empty ? (
            <div
              role="group"
              aria-label={t("Show")}
              className="mt-3 flex gap-2"
            >
              {ROLES.map((r) => (
                <Chip
                  key={r.key}
                  label={r.label}
                  kind={role === r.key ? "selected" : "default"}
                  onClick={() => setRole(r.key)}
                />
              ))}
            </div>
          ) : null}
          {state.status === "loading" ? <Skeletons /> : null}
          {state.status === "error" ? (
            <AdsStateMessage
              bodyClassName="max-w-[280px]"
              kind={state.offline ? "offline" : "error"}
              className="my-auto"
              title={t("Couldn't load attendees")}
              body={t("Check your connection and try again.")}
              actionLabel={t("Try Again")}
              onAction={list.reload}
            />
          ) : null}
          {empty ? (
            <AdsStateMessage
              bodyClassName="max-w-[280px]"
              kind="empty"
              icon={Users}
              className="my-auto"
              title={
                tab === "going"
                  ? t("No one has said Going yet")
                  : t("No one is interested yet")
              }
              body={t("Share the event so people can RSVP.")}
              actionLabel={t("Share Event")}
              onAction={() => void share()}
            />
          ) : null}
          {state.status === "ready" && !empty ? (
            rows.length === 0 ? (
              <p className="px-2 py-16 text-center text-body text-text-2">
                {t("No attendees match")}
              </p>
            ) : (
              <ul className="mt-4" aria-label={t("Attendees")}>
                {rows.map((a) => (
                  <Row
                    key={a.account.id}
                    attendee={a}
                    onFollow={(u) => void list.follow(u)}
                    canFollow={ev?.is_host === true}
                  />
                ))}
              </ul>
            )
          ) : null}
          {state.status === "ready" ? (
            <PagedFooter
              hasMore={list.more.hasMore}
              loading={list.more.loadingMore}
              failed={list.more.loadMoreFailed}
              onLoadMore={list.more.loadMore}
              count={state.data.length}
              skeleton={<Skeletons count={3} />}
              testId="attendees-footer"
            />
          ) : null}
        </>
      )}
    </LiveColumn>
  );
}
