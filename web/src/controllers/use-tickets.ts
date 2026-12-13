"use client";

// Event tickets (R23): the host's tier editor and sales, the buyer's checkout
// and My Tickets.
import { useCallback, useEffect, useRef, useState } from "react";
import { ApiError } from "@/lib/api";
import { currencyExponent } from "@/lib/format";
import { eventsRepo } from "@/models/repositories/live-repo";
import { ticketsRepo } from "@/models/repositories/ticketing-repo";
import type { EventItem } from "@/models/entities/live";
import type {
  EventSales,
  IssuedTicket,
  MyTicket,
  TicketOrder,
  TicketTier,
  TicketTierWrite,
} from "@/models/entities/ticketing";
import { useLoad } from "./use-load";
import { usePagedLoad } from "./use-paged-load";
import { N_ } from "@/i18n/marker";
import { tNow } from "@/i18n/marker";

export const MAX_PER_ORDER = 6;
export const VERIFY_POLL_MS = 800;
export const VERIFY_TRIES = 6;

/** What a tier says about itself on a card or a row. */
export function tierAvailability(tier: TicketTier): "open" | "sold_out" {
  return tier.remaining > 0 ? "open" : "sold_out";
}

/** The most tickets one order may take from a tier. */
export function maxQuantity(tier: TicketTier): number {
  return Math.max(0, Math.min(MAX_PER_ORDER, tier.remaining));
}

/** The order's total in minor units. */
export function orderTotal(tier: TicketTier, quantity: number): number {
  return tier.price_minor * quantity;
}

export interface TierFieldErrors {
  name?: string;
  price?: string;
  quantity?: string;
}

/** The host's tier form, checked before it is sent; amounts are whole minor units. */
export function checkTierForm(input: {
  name: string;
  priceMinor: number | null;
  quantity: number | null;
}): TierFieldErrors {
  const errors: TierFieldErrors = {};
  if (input.name.trim() === "") errors.name = "Name this tier";
  if (
    input.priceMinor === null ||
    !Number.isInteger(input.priceMinor) ||
    input.priceMinor < 0
  ) {
    errors.price = "Enter a price, or 0 for free";
  }
  if (
    input.quantity === null ||
    !Number.isInteger(input.quantity) ||
    input.quantity < 1
  ) {
    errors.quantity = "Enter how many tickets";
  }
  return errors;
}

/** The host's tiers for one event, with add, edit and remove. */
export function useTierEditor(eventId: string) {
  const { state, update, reload } = useLoad<TicketTier[]>(
    async () => (await ticketsRepo.tiers(eventId)).items,
    eventId,
  );
  const [failure, setFailure] = useState<string | null>(null);

  const fail = (error: unknown, fallback: string) => {
    setFailure(
      error instanceof ApiError && error.status !== 0 && error.message
        ? error.message
        : fallback,
    );
    return false;
  };

  const add = useCallback(
    async (body: TicketTierWrite) => {
      setFailure(null);
      try {
        const tier = await ticketsRepo.addTier(eventId, body);
        update((rows) => [...rows, tier]);
        return true;
      } catch (error) {
        return fail(error, "Couldn't add this tier");
      }
    },
    [eventId, update],
  );

  const edit = useCallback(
    async (id: string, body: Partial<TicketTierWrite>) => {
      setFailure(null);
      try {
        const tier = await ticketsRepo.updateTier(id, body);
        update((rows) => rows.map((t) => (t.id === id ? tier : t)));
        return true;
      } catch (error) {
        return fail(error, "Couldn't save this tier");
      }
    },
    [update],
  );

  const remove = useCallback(
    async (id: string) => {
      setFailure(null);
      try {
        await ticketsRepo.removeTier(id);
        update((rows) => rows.filter((t) => t.id !== id));
        return true;
      } catch (error) {
        return fail(error, "Couldn't remove this tier");
      }
    },
    [update],
  );

  return {
    state,
    reload,
    add,
    edit,
    remove,
    failure,
    clearFailure: () => setFailure(null),
  };
}

/** The host's sales summary for one event. */
export function useSales(eventId: string) {
  const { state, reload } = useLoad<EventSales>(
    () => ticketsRepo.sales(eventId),
    eventId,
  );
  return { state, reload };
}

/** The public tiers of an event, for the buyer. */
export function useEventTiers(eventId: string | null, enabled: boolean) {
  const { state, reload } = useLoad<TicketTier[]>(
    async () =>
      eventId && enabled ? (await ticketsRepo.tiers(eventId)).items : [],
    `${eventId ?? ""}:${enabled}`,
  );
  return { state, reload };
}

/** The codes the viewer already holds for one event, so a reload still says so. */
export function useHeldTickets(eventId: string, refreshKey: unknown) {
  const { state } = useLoad<IssuedTicket[]>(
    async () =>
      (await ticketsRepo.mine()).items
        .filter((row) => row.event.id === eventId)
        .map((row) => row.ticket),
    `held-${eventId}-${String(refreshKey)}`,
  );
  return state.status === "ready" ? state.data : [];
}

export type CheckoutState =
  | { status: "idle" }
  | { status: "paying" }
  | { status: "done"; order: TicketOrder; tickets: IssuedTicket[] }
  | { status: "error"; code: string; message: string };

const sleep = (ms: number) => new Promise((r) => setTimeout(r, ms));

/**
 * Buying: one checkout, then a read of the outcome until the order is paid.
 * A free tier is paid at once; a paid one settles through the test checkout.
 */
export function useTicketCheckout(event: EventItem | null) {
  const [state, setState] = useState<CheckoutState>({ status: "idle" });
  const alive = useRef(true);
  useEffect(() => {
    alive.current = true;
    return () => {
      alive.current = false;
    };
  }, []);

  const buy = useCallback(
    async (tier: TicketTier, quantity: number, onPaid?: () => void) => {
      if (!event) return;
      setState({ status: "paying" });
      try {
        const { order, checkout } = await ticketsRepo.checkout(
          event.id,
          tier.id,
          quantity,
        );
        if (checkout.url) window.location.assign(checkout.url);
        // One read always follows the checkout: it carries the issued codes.
        let settled = await ticketsRepo.verifyPayment(
          order.id,
          order.reference,
        );
        for (
          let tries = 1;
          settled.order.status === "pending" && tries < VERIFY_TRIES;
          tries += 1
        ) {
          await sleep(VERIFY_POLL_MS);
          settled = await ticketsRepo.verifyPayment(order.id, order.reference);
        }
        if (!alive.current) return;
        if (settled.order.status === "paid") {
          setState({
            status: "done",
            order: settled.order,
            tickets: settled.tickets,
          });
          onPaid?.();
        } else {
          setState({
            status: "error",
            code: settled.order.status,
            message: N_("Payment didn't go through"),
          });
        }
      } catch (error) {
        if (!alive.current) return;
        const code = error instanceof ApiError ? error.code : "failed";
        setState({
          status: "error",
          code,
          message:
            code === "sold_out"
              ? tNow("Not enough tickets left")
              : code === "event_ended"
                ? tNow("This event has ended")
                : tNow("Couldn't buy these tickets"),
        });
      }
    },
    [event],
  );

  return { state, buy, reset: () => setState({ status: "idle" }) };
}

/** My Tickets: every ticket bought, soonest event first. */
export function useMyTickets() {
  const { state, reload, more } = usePagedLoad<MyTicket>(
    (cursor) => (cursor ? ticketsRepo.mine(cursor) : ticketsRepo.mine()),
    "tickets",
    (row) => row.ticket.id,
  );
  return { state, reload, more };
}

/** The signed-in host's own events, drafts and past ones included. */
export function useMyEvents() {
  const { state, update, reload, more } = usePagedLoad<EventItem>(
    (cursor) =>
      eventsRepo.list(cursor ? { mine: true, cursor } : { mine: true }),
    "mine",
  );
  const [failure, setFailure] = useState<string | null>(null);

  const patch = useCallback(
    (event: EventItem) =>
      update((rows) => rows.map((e) => (e.id === event.id ? event : e))),
    [update],
  );

  const setStatus = useCallback(
    async (event: EventItem, status: "published" | "cancelled") => {
      setFailure(null);
      try {
        patch(await eventsRepo.update(event.id, { status }));
        return true;
      } catch {
        setFailure(
          status === "published"
            ? "Couldn't publish this event"
            : "Couldn't cancel this event",
        );
        return false;
      }
    },
    [patch],
  );

  const remove = useCallback(
    async (event: EventItem) => {
      setFailure(null);
      try {
        await eventsRepo.remove(event.id);
        update((rows) => rows.filter((e) => e.id !== event.id));
        return true;
      } catch {
        setFailure("Couldn't delete this draft");
        return false;
      }
    },
    [update],
  );

  return {
    state,
    reload,
    more,
    publish: (event: EventItem) => setStatus(event, "published"),
    cancel: (event: EventItem) => setStatus(event, "cancelled"),
    remove,
    failure,
    clearFailure: () => setFailure(null),
  };
}

export type MyEventsTab = "drafts" | "published" | "past";

/** Which tab an event of the host's belongs to. */
export function myEventTab(event: EventItem, now = Date.now()): MyEventsTab {
  if (event.status === "draft") return "drafts";
  if (event.status === "cancelled" || Date.parse(event.ends_at) < now) {
    return "past";
  }
  return "published";
}

/** "12.50" in a currency with two decimals is 1250 minor units; null when it isn't an amount. */
export function parsePriceMinor(text: string, currency: string): number | null {
  const clean = text.trim().replace(/,/g, "");
  if (!/^\d+(\.\d+)?$/.test(clean)) return null;
  const exponent = currencyExponent(currency);
  const [whole, fraction = ""] = clean.split(".");
  if (fraction.length > exponent) return null;
  return (
    Number(whole) * 10 ** exponent + Number(fraction.padEnd(exponent, "0") || 0)
  );
}

/** A price as it is typed into the tier form: whole units, decimals only when it has them. */
export function priceInput(minor: number, currency: string): string {
  const exponent = currencyExponent(currency);
  if (exponent === 0) return String(minor);
  const divisor = 10 ** exponent;
  const fraction = minor % divisor;
  return fraction === 0
    ? String(Math.floor(minor / divisor))
    : `${Math.floor(minor / divisor)}.${String(fraction).padStart(exponent, "0")}`;
}
