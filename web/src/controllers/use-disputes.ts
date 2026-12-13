"use client";

// The staff disputes list: orders under dispute with the payment held on
// each, and the settlement that releases, refunds or splits it.
import { useCallback, useEffect, useState } from "react";
import type { DisputeOutcome, StaffDispute } from "@/models";
import { ApiError } from "@/lib/api";
import { moderationRepo } from "@/models/repositories/moderation-repo";
import { useMorePages } from "./use-more-pages";

export function useDisputes() {
  const [disputes, setDisputes] = useState<StaffDispute[]>([]);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState(false);
  const [forbidden, setForbidden] = useState(false);
  const more = useMorePages<StaffDispute>(
    (cursor) => moderationRepo.disputes(cursor),
    (items) =>
      setDisputes((current) => [
        ...current,
        ...items.filter((d) => !current.some((c) => c.order_id === d.order_id)),
      ]),
  );
  const { start: startMore } = more;

  const load = useCallback(
    () =>
      moderationRepo.disputes().then(
        (page) => {
          setDisputes(page.items);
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

  /** Settles one dispute; it leaves the list at once. */
  const settle = useCallback(
    async (orderId: string, outcome: DisputeOutcome, refundCents?: number) => {
      await moderationRepo.resolveDispute(orderId, outcome, refundCents);
      setDisputes((current) => current.filter((d) => d.order_id !== orderId));
    },
    [],
  );

  return { disputes, loading, error, forbidden, reload, settle, more };
}
