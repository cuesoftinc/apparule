"use client";

// Invite designers (R23): the host searches by username, adds a message and
// sends the invite; the list under it shows each invite and its state, with
// Withdraw on a pending one.
import { BareInput } from "@/components/ui/Input";
import { Pressable } from "@/components/ui/Pressable";
import { Lock, Search } from "@/components/icons";
import { useState } from "react";
import { AdsStateMessage } from "@/components/ads/AdsStateMessage";
import { TextField } from "@/components/ui/FormFields";
import { AppPage } from "@/components/dashboard/page-scaffold";
import { Avatar } from "@/components/ui/Avatar";
import { Button } from "@/components/ui/Button";
import { SearchClearButton } from "@/components/ui/SearchClearButton";
import { SkeletonBlock } from "@/components/ui/Skeleton";
import { hostingAccess, useEvent } from "@/controllers/use-events";
import {
  INVITE_MESSAGE_MAX,
  useDesignerSearch,
  useEventInvites,
} from "@/controllers/use-invites";
import { useAuth } from "@/auth/AuthContext";
import type { UserSummary } from "@/models/entities/profile";
import type { InviteState } from "@/models/entities/ticketing";
import { LIVE_PHONE_COLUMN, LivePageHeader, LiveState } from "./live-page";
import { PillButton } from "./organiser-parts";
import { useT } from "@/i18n/I18nProvider";
import { N_ } from "@/i18n/marker";

const STATE_LABEL: Record<InviteState, string> = {
  pending: N_("Waiting"),
  accepted: "Accepted",
  declined: N_("Declined"),
  withdrawn: "Withdrawn",
};

function RowsSkeleton({ rows }: { rows: number }) {
  return (
    <ul aria-hidden data-testid="invites-skeleton" className="mt-3">
      {Array.from({ length: rows }, (_, i) => (
        <li key={i} className="flex h-[60px] items-center gap-3">
          <SkeletonBlock className="size-11 shrink-0 rounded-pill" />
          <span className="flex min-w-0 flex-1 flex-col gap-2">
            <SkeletonBlock className="h-3 w-32 rounded-pill" />
            <SkeletonBlock className="h-2.5 w-20 rounded-pill" />
          </span>
          <SkeletonBlock className="h-8 w-20 rounded-pill" />
        </li>
      ))}
    </ul>
  );
}

export function HostInvitesScreen({ eventId }: { eventId: string }) {
  const t = useT();
  const { account } = useAuth();
  const access = hostingAccess(account);
  const event = useEvent(eventId);
  const invites = useEventInvites(eventId);
  const [query, setQuery] = useState("");
  const [picked, setPicked] = useState<UserSummary | null>(null);
  const [message, setMessage] = useState("");
  const search = useDesignerSearch(query, access === "allowed");
  const back = {
    label: N_("Back to event"),
    href: `/dashboard/events/${eventId}`,
  };

  const hostEvent = event.state.status === "ready" ? event.state.data : null;
  if (
    access !== "allowed" ||
    event.state.status === "denied" ||
    (hostEvent !== null && !hostEvent.is_host)
  ) {
    return (
      <AppPage className={LIVE_PHONE_COLUMN}>
        <div
          data-testid="host-invites"
          data-state="denied"
          className="flex flex-1 flex-col"
        >
          <LivePageHeader title={t("Invite Designers")} back={back} />
          <LiveState>
            <AdsStateMessage
              bodyClassName="max-w-[280px]"
              kind="denied"
              icon={Lock}
              title={t("Only the host invites designers")}
              body={t("Open an event you host to invite designers.")}
              actionLabel={t("My Events")}
              actionHref="/dashboard/events/mine"
            />
          </LiveState>
        </div>
      </AppPage>
    );
  }

  const rows = invites.state.status === "ready" ? invites.state.data : [];
  const invitedNames = new Set(
    rows
      .filter((r) => r.state === "pending" || r.state === "accepted")
      .map((r) => r.invitee.username),
  );
  const results = search.items.filter(
    (d) => d.is_designer && d.username !== account?.username,
  );

  const send = async () => {
    if (!picked) return;
    const ok = await invites.invite(picked.username, message);
    if (ok) {
      setPicked(null);
      setMessage("");
      setQuery("");
    }
  };

  return (
    <AppPage className={LIVE_PHONE_COLUMN}>
      <div
        data-testid="host-invites"
        data-state={invites.state.status}
        className="flex flex-1 flex-col"
      >
        <LivePageHeader title={t("Invite Designers")} back={back} />
        <div className="grid items-start gap-x-10 gap-y-8 px-page pb-10 pt-3 md:px-0 md:pt-6 min-[900px]:grid-cols-2">
          <section aria-labelledby="invite-new-heading" className="min-w-0">
            <h2
              id="invite-new-heading"
              className="text-body font-semibold text-text"
            >
              {hostEvent
                ? t("For {title}", { title: hostEvent.title })
                : t("New Invite")}
            </h2>
            <div className="mt-3 flex h-11 items-center gap-2 rounded-card bg-raised ps-3 pe-1">
              <Search size={18} className="shrink-0 text-text-2" aria-hidden />
              <BareInput
                type="text"
                role="searchbox"
                aria-label={t("Search designers")}
                placeholder={t("Search by username")}
                value={query}
                onChange={(e) => {
                  setQuery(e.target.value);
                  setPicked(null);
                }}
                autoComplete="off"
                enterKeyHint="search"
                className="h-full min-w-0 flex-1 bg-transparent text-body text-text outline-none placeholder:text-text-2"
              />
              {query.length > 0 ? (
                <SearchClearButton size={18} onClear={() => setQuery("")} />
              ) : null}
            </div>
            {search.loading ? <RowsSkeleton rows={4} /> : null}
            {!search.loading && search.failed ? (
              <p role="alert" className="mt-3 text-body text-text-2">
                {t("Couldn’t search designers.")}
              </p>
            ) : null}
            {!search.loading && !search.failed && results.length === 0 ? (
              <p className="py-6 text-center text-body text-text-2">
                {t("No designer matches your search")}
              </p>
            ) : null}
            {!search.loading && results.length > 0 && query.trim() === "" ? (
              <p className="mt-3 text-caption text-text-2">
                {t("Suggested designers")}
              </p>
            ) : null}
            {!search.loading && results.length > 0 ? (
              <div
                role="radiogroup"
                aria-label={t("Designers")}
                className="mt-2 flex flex-col"
              >
                {results.map((d) => {
                  const already = invitedNames.has(d.username);
                  const on = picked?.username === d.username;
                  return (
                    <Pressable
                      key={d.username}
                      type="button"
                      role="radio"
                      aria-checked={on}
                      disabled={already}
                      data-testid="invite-candidate"
                      onClick={() => setPicked(d)}
                      className="flex h-[60px] w-full cursor-pointer items-center gap-3 rounded-card px-2 text-start transition-colors duration-120 ease-standard hover:bg-hover active:bg-pressed disabled:cursor-not-allowed disabled:opacity-50 motion-reduce:transition-none aria-checked:bg-raised"
                    >
                      <Avatar
                        size={44}
                        name={d.display_name}
                        src={d.avatar_url}
                      />
                      <span className="flex min-w-0 flex-1 flex-col">
                        <span className="truncate text-body font-semibold text-text">
                          {d.display_name}
                        </span>
                        <span className="truncate text-caption text-text-2">
                          @{d.username}
                          {already ? ` · ${t("Invited")}` : ""}
                        </span>
                      </span>
                    </Pressable>
                  );
                })}
              </div>
            ) : null}
            <div className="mt-4">
              <TextField
                label={t("Message (Optional)")}
                value={message}
                maxLength={INVITE_MESSAGE_MAX}
                placeholder={t("Say what you have in mind")}
                onChange={(e) => setMessage(e.target.value)}
              />
            </div>
            {invites.failure ? (
              <p role="alert" className="mt-2 text-caption text-error">
                {invites.failure}
              </p>
            ) : null}
            <Button
              className="mt-4 w-full"
              disabled={!picked}
              loading={invites.busy}
              onClick={() => void send()}
            >
              {picked
                ? t("Invite {displayName}", {
                    displayName: picked.display_name,
                  })
                : t("Send Invite")}
            </Button>
          </section>
          <section aria-labelledby="invite-list-heading" className="min-w-0">
            <h2
              id="invite-list-heading"
              className="text-body font-semibold text-text"
            >
              {t("Sent Invites")}
            </h2>
            {invites.state.status === "loading" ? (
              <RowsSkeleton rows={3} />
            ) : null}
            {invites.state.status === "error" ? (
              <AdsStateMessage
                bodyClassName="max-w-[280px]"
                kind={invites.state.offline ? "offline" : "error"}
                title={t("Couldn't load invites")}
                body={t("Check your connection and try again.")}
                actionLabel={t("Try Again")}
                onAction={invites.reload}
              />
            ) : null}
            {invites.state.status === "ready" && rows.length === 0 ? (
              <p className="py-6 text-body text-text-2">
                {t("No invites sent yet.")}
              </p>
            ) : null}
            {rows.length > 0 ? (
              <ul aria-label={t("Sent invites")} className="mt-3">
                {rows.map((r) => (
                  <li
                    key={r.id}
                    data-testid="invite-row"
                    data-state={r.state}
                    className="flex h-[60px] items-center gap-3"
                  >
                    <Avatar
                      size={44}
                      name={r.invitee.display_name}
                      src={r.invitee.avatar_url}
                    />
                    <span className="flex min-w-0 flex-1 flex-col">
                      <span className="truncate text-body font-semibold text-text">
                        {r.invitee.display_name}
                      </span>
                      <span className="truncate text-caption text-text-2">
                        {STATE_LABEL[r.state]}
                      </span>
                    </span>
                    {r.state === "pending" ? (
                      <PillButton
                        aria-label={t("Withdraw invite to {displayName}", {
                          displayName: r.invitee.display_name,
                        })}
                        onClick={() => void invites.withdraw(r.id)}
                      >
                        {t("Withdraw")}
                      </PillButton>
                    ) : null}
                  </li>
                ))}
              </ul>
            ) : null}
          </section>
        </div>
      </div>
    </AppPage>
  );
}
