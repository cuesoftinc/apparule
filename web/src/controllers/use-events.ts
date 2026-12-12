"use client";

// Events and fashion weeks controllers (pages.md D-4, LV6 to LV11): the list
// with its city filters, one event with RSVP and follow, the guest list, the
// create form, and the fashion weeks.
import { useCallback, useState } from "react";
import { ApiError } from "@/lib/api";
import {
  eventsRepo,
  fashionWeeksRepo,
  followRepo,
} from "@/models/repositories/live-repo";
import type {
  Attendee,
  EventItem,
  EventWrite,
  FashionWeek,
  RsvpState,
} from "@/models/entities/live";
import { useLoad } from "./use-load";
import { usePagedLoad } from "./use-paged-load";
import { useOnBlockChange } from "./block-events";
import { N_ } from "@/i18n/marker";
import { tNow } from "@/i18n/marker";

export type EventFilter =
  | { kind: "all" }
  | { kind: "week" }
  | { kind: "city"; city: string }
  | { kind: "fashionWeek"; slug: string };

export const EVENT_CITIES = ["Lagos", "Abuja", "London"] as const;

const WEEK_MS = 7 * 24 * 60 * 60 * 1000;

/** The event as it reads once the viewer answers `next` (a second tap clears it). */
export function withRsvp(event: EventItem, next: RsvpState): EventItem {
  const was = event.my_rsvp?.state;
  const clear = was === next;
  const delta = (state: RsvpState) =>
    (next === state && !clear ? 1 : 0) - (was === state ? 1 : 0);
  return {
    ...event,
    my_rsvp: clear ? undefined : { state: next, remind: true },
    going_count: event.going_count + delta("going"),
    interested_count: event.interested_count + delta("interested"),
  };
}

/** LV11: published events, soonest first, narrowed by one chip. */
export function useEvents(filter: EventFilter) {
  const key =
    filter.kind === "city"
      ? filter.city
      : filter.kind === "fashionWeek"
        ? `week:${filter.slug}`
        : filter.kind;
  const { state, update, reload, more } = usePagedLoad<EventItem>((cursor) => {
    const now = Date.now();
    return eventsRepo.list({
      ...(filter.kind === "city"
        ? { city: filter.city }
        : filter.kind === "fashionWeek"
          ? { fashionWeek: filter.slug }
          : filter.kind === "week"
            ? {
                from: new Date(now).toISOString(),
                to: new Date(now + WEEK_MS).toISOString(),
              }
            : {}),
      ...(cursor ? { cursor } : {}),
    });
  }, key);
  // The post-block step: a blocked host's events leave the list at once.
  useOnBlockChange(() => reload());

  const patch = useCallback(
    (event: EventItem) =>
      update((rows) => rows.map((e) => (e.id === event.id ? event : e))),
    [update],
  );
  return { state, reload, patch, more };
}

/** LV6: one event. */
export function useEvent(id: string | null) {
  const { state, update, reload } = useLoad<EventItem | null>(
    async () => (id ? eventsRepo.get(id) : null),
    id ?? "",
  );
  const patch = useCallback(
    (event: EventItem) =>
      update((current) => (current?.id === event.id ? event : current)),
    [update],
  );
  return { state, reload, patch };
}

/**
 * RSVP and Follow on an event: optimistic through `apply`, rolled back when
 * the call fails.
 */
export function useEventActions(apply: (event: EventItem) => void) {
  const [failed, setFailed] = useState<string | null>(null);

  const rsvp = useCallback(
    async (before: EventItem, next: RsvpState) => {
      setFailed(null);
      apply(withRsvp(before, next));
      try {
        const saved =
          before.my_rsvp?.state === next
            ? await eventsRepo.unrsvp(before.id)
            : await eventsRepo.rsvp(before.id, next);
        apply(saved);
      } catch (error) {
        apply(before);
        setFailed(
          error instanceof ApiError && error.code === "event_cancelled"
            ? "This event was cancelled"
            : error instanceof ApiError && error.code === "event_ended"
              ? "This event has ended"
              : "Couldn't save your answer",
        );
      }
    },
    [apply],
  );

  const follow = useCallback(
    async (before: EventItem, on: boolean) => {
      if (!before.host) return;
      const { username } = before.host;
      apply({ ...before, host_followed: on });
      try {
        await (on
          ? followRepo.follow(username)
          : followRepo.unfollow(username));
      } catch {
        apply(before);
      }
    },
    [apply],
  );

  return { rsvp, follow, failed, clear: () => setFailed(null) };
}

/** LV8: the host's guest list for Going or Interested. */
export function useAttendees(id: string, tab: RsvpState) {
  const { state, update, reload, more } = usePagedLoad<Attendee>(
    (cursor) =>
      cursor
        ? eventsRepo.attendees(id, tab, cursor)
        : eventsRepo.attendees(id, tab),
    `${id}:${tab}`,
    (a) => a.account.id,
  );
  const follow = useCallback(
    async (username: string) => {
      const mark = (followed: boolean) =>
        update((rows) =>
          rows.map((a) =>
            a.account.username === username ? { ...a, followed } : a,
          ),
        );
      mark(true);
      try {
        await followRepo.follow(username);
      } catch {
        mark(false);
      }
    },
    [update],
  );
  return { state, reload, follow, more };
}

export interface CreateEventFailure {
  field: "title" | "starts_at" | null;
  message: string;
}

/** LV7: saves an event as a draft or publishes it; the API's rules come back as field errors. */
export function useCreateEvent() {
  const [busy, setBusy] = useState(false);
  const [failure, setFailure] = useState<CreateEventFailure | null>(null);

  const run = useCallback(
    async (save: () => Promise<EventItem>, publish: boolean) => {
      setBusy(true);
      setFailure(null);
      try {
        const saved = await save();
        // The API starts every event as a draft; publishing is a second step.
        if (publish && saved.status === "draft") {
          return await eventsRepo.update(saved.id, { status: "published" });
        }
        return saved;
      } catch (error) {
        if (error instanceof ApiError && error.status === 422) {
          const field = error.details?.field;
          setFailure({
            field: field === "title" || field === "starts_at" ? field : null,
            message:
              error.code === "event_in_past"
                ? tNow("Pick a time in the future")
                : error.code === "validation_failed" && field === "title"
                  ? tNow("Add an event name")
                  : error.message,
          });
        } else if (error instanceof ApiError && error.status === 403) {
          setFailure({
            field: null,
            message: N_("Events are for organiser and designer accounts"),
          });
        } else {
          setFailure({
            field: null,
            message: publish
              ? tNow("Couldn't publish this event")
              : tNow("Couldn't save this event"),
          });
        }
        return null;
      } finally {
        setBusy(false);
      }
    },
    [],
  );

  /** Creates the event, then publishes it unless it stays a draft. */
  const publish = useCallback(
    (body: EventWrite, asDraft = false) =>
      run(() => eventsRepo.create(body), !asDraft),
    [run],
  );
  /** Edits an event; a draft is published when `publishNow` is set. */
  const save = useCallback(
    (id: string, body: Partial<EventWrite>, publishNow = false) =>
      run(() => eventsRepo.update(id, body), publishNow),
    [run],
  );
  return { publish, save, busy, failure, clear: () => setFailure(null) };
}

/** LV9: every fashion week the staff entered. */
export function useFashionWeeks() {
  const { state, reload } = useLoad<FashionWeek[]>(
    async () => (await fashionWeeksRepo.list()).items,
  );
  return { state, reload };
}

/** LV10: one fashion week with its runways and events. */
export function useFashionWeek(slug: string | null) {
  const { state, reload } = useLoad<FashionWeek | null>(
    async () => (slug ? fashionWeeksRepo.get(slug) : null),
    slug ?? "",
  );
  return { state, reload };
}

/** Whether the account may host events and go live, and why not (R31: under 18 never). */
export function hostingAccess(
  account: {
    designer: { enabled: boolean };
    roles?: string[];
    age_band?: "13_17" | "18_plus" | null;
  } | null,
): "allowed" | "minor" | "role" {
  if (!account) return "role";
  if (account.age_band === "13_17") return "minor";
  return account.designer.enabled || account.roles?.includes("organiser")
    ? "allowed"
    : "role";
}
