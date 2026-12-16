"use client";

// The staff money list: outcomes nobody has resolved, and closing one with a note.
import { useCallback, useEffect, useState } from "react";
import type { StaffMoneyOutcome } from "@/models";
import { ApiError } from "@/lib/api";
import { moderationRepo } from "@/models/repositories/moderation-repo";
import { useMorePages } from "./use-more-pages";

export function useMoneyOutcomes() {
  const [outcomes, setOutcomes] = useState<StaffMoneyOutcome[]>([]);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState(false);
  const [forbidden, setForbidden] = useState(false);
  const more = useMorePages<StaffMoneyOutcome>(
    (cursor) => moderationRepo.moneyOutcomes(cursor),
    (items) =>
      setOutcomes((current) => [
        ...current,
        ...items.filter((o) => !current.some((c) => c.id === o.id)),
      ]),
  );
  const { start: startMore } = more;

  const load = useCallback(
    () =>
      moderationRepo.moneyOutcomes().then(
        (page) => {
          setOutcomes(page.items);
          startMore(page.next_cursor);
          setError(false);
          setForbidden(false);
          setLoading(false);
        },
        (e: unknown) => {
          if (e instanceof ApiError && e.code === "forbidden") {
            setForbidden(true);
          } else {
            setError(true);
          }
          setLoading(false);
        },
      ),
    [startMore],
  );

  useEffect(() => {
    void load();
  }, [load]);

  const reload = useCallback(() => {
    setLoading(true);
    return load();
  }, [load]);

  /** Closes one outcome; it leaves the list at once. */
  const resolve = useCallback(async (id: string, note: string) => {
    await moderationRepo.resolveMoney(id, note);
    setOutcomes((current) => current.filter((o) => o.id !== id));
  }, []);

  /** Sends a failed payout again; its items leave the list at once. */
  const resend = useCallback(async (id: string) => {
    await moderationRepo.resendPayout(id);
    setOutcomes((current) => current.filter((o) => o.id !== id));
  }, []);

  /** An outcome someone else closed leaves the list without a second call. */
  const drop = useCallback(
    (id: string) =>
      setOutcomes((current) => current.filter((o) => o.id !== id)),
    [],
  );

  return {
    outcomes,
    loading,
    error,
    forbidden,
    reload,
    resolve,
    resend,
    drop,
    more,
  };
}
