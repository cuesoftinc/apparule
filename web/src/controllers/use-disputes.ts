"use client";

// The staff disputes list: orders under dispute with the payment held on
// each, and the settlement that releases, refunds or splits it.
import { useCallback, useEffect, useState } from "react";
import type { DisputeOutcome, StaffDispute } from "@/models";
import { ApiError } from "@/lib/api";
import { moderationRepo } from "@/models/repositories/moderation-repo";

export function useDisputes() {
  const [disputes, setDisputes] = useState<StaffDispute[]>([]);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState(false);
  const [forbidden, setForbidden] = useState(false);

  const load = useCallback(
    () =>
      moderationRepo.disputes().then(
        (page) => {
          setDisputes(page.items);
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
    [],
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

  return { disputes, loading, error, forbidden, reload, settle };
}
