"use client";

// What the organiser work adds to an event page (R23): the buyer's tickets
// the line-up of accepted designers, the
// designer's own invite, and the host's tools. All parts are designed ones.
import { Pressable } from "@/components/ui/Pressable";
import clsx from "clsx";
import { Minus, Plus, Ticket } from "@/components/icons";
import Link from "next/link";
import { useRouter } from "next/navigation";
import { useState } from "react";
import { Avatar } from "@/components/ui/Avatar";
import { Button } from "@/components/ui/Button";
import { Sheet } from "@/components/ui/Sheet";
import { SkeletonBlock } from "@/components/ui/Skeleton";
import {
  maxQuantity,
  orderTotal,
  tierAvailability,
  useEventTiers,
  useHeldTickets,
  useTicketCheckout,
} from "@/controllers/use-tickets";
import type { IssuedTicket } from "@/models/entities/ticketing";
import { formatMoney } from "@/lib/format";
import type { EventItem } from "@/models/entities/live";
import type { TicketTier } from "@/models/entities/ticketing";
import { eventsRepo } from "@/models/repositories/live-repo";
import { PillButton, PillLink } from "./organiser-parts";
import { useT } from "@/i18n/I18nProvider";
import { tNow } from "@/i18n/marker";

const price = (tier: TicketTier) =>
  tier.price_minor === 0
    ? tNow("Free")
    : formatMoney(tier.price_minor, tier.currency);

/** The ticket rows while the tiers load: the rows, the quantity line, the total and the button. */
export function TicketPanelSkeleton() {
  return (
    <div aria-hidden data-testid="ticket-panel-skeleton" className="mt-4">
      <div className="flex flex-col gap-2">
        {[0, 1].map((i) => (
          <div
            key={i}
            className="flex h-[60px] items-center gap-3 rounded-card border border-border px-page"
          >
            <SkeletonBlock className="size-5 rounded-pill" />
            <SkeletonBlock className="h-3 w-24 rounded-pill" />
            <SkeletonBlock className="ms-auto h-3 w-12 rounded-pill" />
          </div>
        ))}
      </div>
      <div className="mt-4 flex h-10 items-center justify-between">
        <SkeletonBlock className="h-3 w-16 rounded-pill" />
        <SkeletonBlock className="h-8 w-28 rounded-pill" />
      </div>
      <SkeletonBlock className="mt-3 h-12 w-full rounded-card" />
    </div>
  );
}

function Quantity({
  value,
  max,
  onChange,
}: {
  value: number;
  max: number;
  onChange: (next: number) => void;
}) {
  const t = useT();
  const step =
    "grid size-8 cursor-pointer place-items-center rounded-pill border border-border bg-bg text-text transition-colors duration-120 ease-standard hover:bg-hover active:bg-pressed disabled:cursor-not-allowed disabled:opacity-40 motion-reduce:transition-none";
  return (
    <div
      role="group"
      aria-label={t("Quantity")}
      className="flex items-center gap-3"
    >
      <Pressable
        type="button"
        aria-label={t("Fewer tickets")}
        disabled={value <= 1}
        onClick={() => onChange(value - 1)}
        className={step}
      >
        <Minus size={16} aria-hidden />
      </Pressable>
      <span
        aria-live="polite"
        data-testid="ticket-quantity"
        className="tnum w-6 text-center text-body font-semibold text-text"
      >
        {value}
      </span>
      <Pressable
        type="button"
        aria-label={t("More tickets")}
        disabled={value >= max}
        onClick={() => onChange(value + 1)}
        className={step}
      >
        <Plus size={16} aria-hidden />
      </Pressable>
    </div>
  );
}

/** The tickets the viewer holds for this event: how many, their codes and where they live. */
function HeldTickets({ tickets }: { tickets: IssuedTicket[] }) {
  const t = useT();
  return (
    <div
      role="status"
      data-testid="held-tickets"
      className="mt-4 rounded-card border border-border p-4"
    >
      <p className="text-body font-semibold text-text">
        {tickets.length === 1
          ? t("You have a ticket")
          : t("You have {quantity} tickets", { quantity: tickets.length })}
      </p>
      <ul aria-label={t("Ticket codes")} className="mt-2 flex flex-col gap-1">
        {tickets.map((ticket) => (
          <li
            key={ticket.id}
            data-testid="ticket-code"
            className="tnum font-mono text-body-lg font-semibold tracking-wide text-text"
          >
            {ticket.code}
          </li>
        ))}
      </ul>
      <PillLink href="/dashboard/tickets" className="mt-3">
        {t("My Tickets")}
      </PillLink>
    </div>
  );
}

/** Buying tickets on the event page: tier, quantity, total, then the checkout. */
export function TicketPanel({ event }: { event: EventItem }) {
  const t = useT();
  const tiers = useEventTiers(event.id, true);
  const checkout = useTicketCheckout(event);
  const [picked, setPicked] = useState<string | null>(null);
  const [quantity, setQuantity] = useState(1);

  const rows = tiers.state.status === "ready" ? tiers.state.data : [];
  const tier =
    rows.find((t) => t.id === picked) ??
    rows.find((t) => tierAvailability(t) === "open") ??
    null;
  const max = tier ? maxQuantity(tier) : 0;
  const qty = Math.min(Math.max(quantity, 1), Math.max(max, 1));
  const total = tier ? orderTotal(tier, qty) : 0;
  const busy = checkout.state.status === "paying";
  const held = useHeldTickets(event.id, checkout.state.status);

  if (checkout.state.status === "done") {
    const { tickets } = checkout.state;
    return (
      <section
        data-testid="ticket-panel"
        data-state="done"
        aria-labelledby="tickets-heading"
        className="mt-8"
      >
        <h2 id="tickets-heading" className="text-body font-semibold text-text">
          {t("Tickets")}
        </h2>
        <HeldTickets tickets={tickets} />
      </section>
    );
  }

  return (
    <section
      data-testid="ticket-panel"
      data-state={tiers.state.status}
      aria-labelledby="tickets-heading"
      className="mt-8"
    >
      <h2 id="tickets-heading" className="text-body font-semibold text-text">
        {t("Tickets")}
      </h2>
      {held.length > 0 ? <HeldTickets tickets={held} /> : null}
      {tiers.state.status === "loading" ? <TicketPanelSkeleton /> : null}
      {tiers.state.status === "error" || tiers.state.status === "denied" ? (
        <div role="alert" className="mt-4 text-body text-text-2">
          {t("Couldn’t load tickets.")}{" "}
          <Pressable
            type="button"
            onClick={tiers.reload}
            className="cursor-pointer font-semibold text-accent-text hover:underline"
          >
            {t("Try Again")}
          </Pressable>
        </div>
      ) : null}
      {tiers.state.status === "ready" ? (
        <>
          <div
            role="radiogroup"
            aria-label={t("Ticket type")}
            className="mt-4 flex flex-col gap-2"
          >
            {rows.map((row) => {
              const soldOut = tierAvailability(row) === "sold_out";
              const on = tier?.id === row.id;
              return (
                <Pressable
                  key={row.id}
                  type="button"
                  role="radio"
                  aria-checked={on}
                  disabled={soldOut}
                  data-testid="ticket-tier"
                  onClick={() => {
                    setPicked(row.id);
                    setQuantity(1);
                  }}
                  className={clsx(
                    "flex h-[60px] w-full cursor-pointer items-center gap-3 rounded-card border px-page text-start transition-colors duration-120 ease-standard disabled:cursor-not-allowed disabled:opacity-50 motion-reduce:transition-none",
                    on
                      ? "border-accent bg-accent-tint"
                      : "border-border hover:bg-hover active:bg-pressed",
                  )}
                >
                  <span
                    aria-hidden
                    className={clsx(
                      "grid size-5 shrink-0 place-items-center rounded-pill border-2",
                      on ? "border-accent" : "border-line-strong",
                    )}
                  >
                    {on ? (
                      <span className="size-2.5 rounded-pill bg-accent" />
                    ) : null}
                  </span>
                  <span className="min-w-0 flex-1">
                    <span className="block truncate text-body font-semibold text-text">
                      {row.name}
                    </span>
                    <span className="block text-caption text-text-2">
                      {soldOut
                        ? t("Sold out")
                        : t("{remaining} left", { remaining: row.remaining })}
                    </span>
                  </span>
                  <span className="tnum text-body font-semibold text-text">
                    {price(row)}
                  </span>
                </Pressable>
              );
            })}
          </div>
          <div className="mt-4 flex h-10 items-center justify-between">
            <span className="text-body text-text">{t("Quantity")}</span>
            <Quantity value={qty} max={max} onChange={setQuantity} />
          </div>
          <div className="flex items-baseline justify-between py-2">
            <span className="text-body text-text">{t("Total")}</span>
            <span
              data-testid="ticket-total"
              className="tnum font-display text-title font-semibold text-text"
            >
              {tier
                ? total === 0
                  ? t("Free")
                  : formatMoney(total, tier.currency)
                : "-"}
            </span>
          </div>
          {checkout.state.status === "error" ? (
            <p role="alert" className="mb-2 text-caption text-error">
              {checkout.state.message}
            </p>
          ) : null}
          <Button
            className="w-full"
            disabled={!tier}
            loading={busy}
            onClick={() => {
              if (tier) {
                void checkout.buy(tier, qty, () => tiers.reload());
              }
            }}
          >
            {tier
              ? tier.price_minor === 0
                ? t("Get Tickets")
                : t("Buy Tickets")
              : t("Sold Out")}
          </Button>
        </>
      ) : null}
    </section>
  );
}

/** Accepted designers: the line-up the host built (R23). */
export function LineUp({ event }: { event: EventItem }) {
  const t = useT();
  const designers = event.lineup ?? [];
  if (designers.length === 0) return null;
  return (
    <section
      aria-labelledby="lineup-heading"
      data-testid="lineup"
      className="mt-8"
    >
      <h2 id="lineup-heading" className="text-body font-semibold text-text">
        {t("Line-Up")}
      </h2>
      <ul className="mt-4 flex flex-wrap gap-x-5 gap-y-3">
        {designers.map((d) => (
          <li key={d.id}>
            <Link
              href={`/dashboard/${d.username}`}
              className="flex cursor-pointer items-center gap-3 rounded-card px-1 py-1 transition-colors duration-120 ease-standard hover:bg-hover active:bg-pressed motion-reduce:transition-none"
            >
              <Avatar size={44} name={d.display_name} src={d.avatar_url} />
              <span className="font-display text-body font-bold text-text">
                {d.display_name}
              </span>
            </Link>
          </li>
        ))}
      </ul>
    </section>
  );
}

/** A designer's own invite to this event: answer it, or see that they are in. */
export function InviteNotice({ event }: { event: EventItem }) {
  const t = useT();
  const invite = event.my_invite;
  if (!invite || (invite.state !== "pending" && invite.state !== "accepted")) {
    return null;
  }
  return (
    <div
      role="status"
      data-testid="invite-notice"
      className="mt-5 flex items-center gap-3 border-b border-border px-3 pb-3"
    >
      <Ticket size={22} className="shrink-0 text-accent" aria-hidden />
      <div className="min-w-0 flex-1">
        <p className="text-body font-semibold text-text">
          {invite.state === "pending"
            ? t("You're invited to show at this event")
            : t("You're in the line-up")}
        </p>
        {invite.state === "accepted" ? (
          <p className="text-caption text-text-2">
            {t("Your looks can link to this event.")}
          </p>
        ) : event.host ? (
          <p className="text-caption text-text-2">
            {t("{displayName} invited you.", {
              displayName: event.host.display_name,
            })}
          </p>
        ) : null}
      </div>
      {invite.state === "pending" ? (
        <PillLink href="/dashboard/events/invites" tone="accent">
          {t("Answer Invite")}
        </PillLink>
      ) : null}
    </div>
  );
}

/** The host's tools on their own event: edit, tickets, invites, publish, cancel and delete a draft. */
export function HostTools({
  event,
  onChange,
}: {
  event: EventItem;
  onChange?: (event: EventItem) => void;
}) {
  const t = useT();
  const router = useRouter();
  const [busy, setBusy] = useState(false);
  const [failure, setFailure] = useState<string | null>(null);
  const [confirming, setConfirming] = useState(false);
  const draft = event.status === "draft";
  const cancelled = event.status === "cancelled";
  const [now] = useState(() => Date.now());
  const ended = Date.parse(event.ends_at) < now;

  const run = async (
    work: () => Promise<EventItem | void>,
    fallback: string,
  ) => {
    setBusy(true);
    setFailure(null);
    try {
      const saved = await work();
      if (saved) onChange?.(saved);
    } catch {
      setFailure(fallback);
    } finally {
      setBusy(false);
    }
  };

  return (
    <section
      aria-labelledby="host-tools-heading"
      data-testid="host-tools"
      className="mt-8"
    >
      <h2 id="host-tools-heading" className="text-body font-semibold text-text">
        {t("Host Tools")}
      </h2>
      {draft ? (
        <p className="mt-2 text-caption text-text-2">
          {t("Only you can see this event until you publish it.")}
        </p>
      ) : null}
      <div className="mt-3 flex flex-wrap gap-2">
        {cancelled ? null : (
          <PillLink href={`/dashboard/events/${event.id}/edit`}>
            {t("Edit")}
          </PillLink>
        )}
        <PillLink href={`/dashboard/events/${event.id}/tickets`}>
          {t("Tickets")}
        </PillLink>
        {cancelled || ended ? null : (
          <PillLink href={`/dashboard/events/${event.id}/invites`}>
            {t("Invite Designers")}
          </PillLink>
        )}
        {draft ? (
          <PillButton
            tone="accent"
            disabled={busy}
            onClick={() =>
              void run(
                () => eventsRepo.update(event.id, { status: "published" }),
                "Couldn't publish this event",
              )
            }
          >
            {t("Publish")}
          </PillButton>
        ) : null}
        {!draft && !cancelled && !ended ? (
          <PillButton disabled={busy} onClick={() => setConfirming(true)}>
            {t("Cancel Event")}
          </PillButton>
        ) : null}
        {draft ? (
          <PillButton
            disabled={busy}
            onClick={() =>
              void run(async () => {
                await eventsRepo.remove(event.id);
                router.push("/dashboard/events/mine");
              }, "Couldn't delete this draft")
            }
          >
            {t("Delete Draft")}
          </PillButton>
        ) : null}
      </div>
      {failure ? (
        <p role="alert" className="mt-2 text-caption text-error">
          {failure}
        </p>
      ) : null}
      <Sheet
        open={confirming}
        onOpenChange={setConfirming}
        title={t("Cancel This Event?")}
        centered
      >
        <p className="text-body text-text-2">
          {t("Everyone who said Going is told it was cancelled.")}
        </p>
        <div className="mt-4 flex gap-2">
          <Button
            kind="secondary"
            className="flex-1"
            onClick={() => setConfirming(false)}
          >
            {t("Keep Event")}
          </Button>
          <Button
            kind="destructive"
            className="flex-1"
            onClick={() => {
              setConfirming(false);
              void run(
                () => eventsRepo.update(event.id, { status: "cancelled" }),
                "Couldn't cancel this event",
              );
            }}
          >
            {t("Cancel Event")}
          </Button>
        </div>
      </Sheet>
    </section>
  );
}
