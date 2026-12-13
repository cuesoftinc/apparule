"use client";

// Designer invites (R23): the host invites designers to an event, the invited
// designer answers from an inbox, and accepted designers form the line-up.
import { useCallback, useEffect, useState } from "react";
import { ApiError } from "@/lib/api";
import { designerRepo } from "@/models/repositories/designer-repo";
import { invitesRepo } from "@/models/repositories/ticketing-repo";
import type { UserSummary } from "@/models/entities/profile";
import type { EventInvite, MyEventInvite } from "@/models/entities/ticketing";
import { useLoad } from "./use-load";

export const INVITE_SEARCH_MS = 250;
export const INVITE_MESSAGE_MAX = 300;

/** The host's invites for one event. */
export function useEventInvites(eventId: string) {
  const { state, update, reload } = useLoad<EventInvite[]>(
    async () => (await invitesRepo.forEvent(eventId)).items,
    eventId,
  );
  const [busy, setBusy] = useState(false);
  const [failure, setFailure] = useState<string | null>(null);

  const invite = useCallback(
    async (username: string, message: string) => {
      setBusy(true);
      setFailure(null);
      try {
        const saved = await invitesRepo.invite(
          eventId,
          username,
          message.trim() || undefined,
        );
        update((rows) => [saved, ...rows.filter((r) => r.id !== saved.id)]);
        return true;
      } catch (error) {
        setFailure(
          error instanceof ApiError && error.code === "already_invited"
            ? "This designer already has an invite"
            : error instanceof ApiError && error.status === 404
              ? "That designer isn't available"
              : "Couldn't send this invite",
        );
        return false;
      } finally {
        setBusy(false);
      }
    },
    [eventId, update],
  );

  const withdraw = useCallback(
    async (id: string) => {
      setFailure(null);
      try {
        await invitesRepo.withdraw(id);
        update((rows) =>
          rows.map((r) =>
            r.id === id ? { ...r, state: "withdrawn" as const } : r,
          ),
        );
      } catch {
        setFailure("Couldn't withdraw this invite");
      }
    },
    [update],
  );

  return {
    state,
    reload,
    invite,
    withdraw,
    busy,
    failure,
    clearFailure: () => setFailure(null),
  };
}

/** Designer search by username or name, answered a moment after the last keystroke. */
export function useDesignerSearch(query: string, enabled: boolean) {
  const [result, setResult] = useState<{
    q: string;
    items: UserSummary[];
    failed: boolean;
  } | null>(null);
  useEffect(() => {
    if (!enabled) return;
    const q = query.trim().replace(/^@/, "");
    let cancelled = false;
    const timer = setTimeout(
      () => {
        // With nothing typed the host sees suggested designers, never the whole directory.
        (q === "" ? designerRepo.suggested() : designerRepo.search(q)).then(
          (page) => {
            if (!cancelled) setResult({ q, items: page.items, failed: false });
          },
          () => {
            if (!cancelled) setResult({ q, items: [], failed: true });
          },
        );
      },
      q === "" ? 0 : INVITE_SEARCH_MS,
    );
    return () => {
      cancelled = true;
      clearTimeout(timer);
    };
  }, [query, enabled]);
  const q = query.trim().replace(/^@/, "");
  return {
    loading: enabled && (result === null || result.q !== q),
    items: result && result.q === q ? result.items : [],
    failed: result?.q === q && result.failed,
  };
}

/** The invited designer's pending invites, with Accept and Decline. */
export function useMyInvites() {
  const { state, update, reload } = useLoad<MyEventInvite[]>(
    async () => (await invitesRepo.mine("pending")).items,
    "my-invites",
  );
  const [busy, setBusy] = useState<string | null>(null);
  const [failure, setFailure] = useState<string | null>(null);

  const answer = useCallback(
    async (id: string, accept: boolean) => {
      setBusy(id);
      setFailure(null);
      try {
        await (accept ? invitesRepo.accept(id) : invitesRepo.decline(id));
        update((rows) => rows.filter((r) => r.id !== id));
        return true;
      } catch (error) {
        setFailure(
          error instanceof ApiError && error.status === 409
            ? "This invite was already answered"
            : "Couldn't save your answer",
        );
        if (error instanceof ApiError && error.status === 409) {
          update((rows) => rows.filter((r) => r.id !== id));
        }
        return false;
      } finally {
        setBusy(null);
      }
    },
    [update],
  );

  return {
    state,
    reload,
    accept: (id: string) => answer(id, true),
    decline: (id: string) => answer(id, false),
    busy,
    failure,
  };
}
