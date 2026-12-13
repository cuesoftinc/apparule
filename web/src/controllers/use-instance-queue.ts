"use client";

// The staff queue of cloud instance requests: the list, and the status change
// that tells the requester.
import { useCallback, useEffect, useState } from "react";
import { ApiError } from "@/lib/api";
import type { InstanceStatusInput, StaffInstanceRequest } from "@/models";
import { cloudRepo } from "@/models/repositories/cloud-repo";

export function useInstanceQueue() {
  const [items, setItems] = useState<StaffInstanceRequest[]>([]);
  const [next, setNext] = useState<string | null>(null);
  const [loading, setLoading] = useState(true);
  const [loadingMore, setLoadingMore] = useState(false);
  const [moreFailed, setMoreFailed] = useState(false);
  const [error, setError] = useState(false);
  const [forbidden, setForbidden] = useState(false);

  const load = useCallback(
    () =>
      cloudRepo.queue().then(
        (page) => {
          setItems(page.items);
          setNext(page.next_cursor);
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

  /** Reads the next page onto the list; a failure leaves what is shown. */
  const more = useCallback(async () => {
    if (!next || loadingMore) return;
    setLoadingMore(true);
    setMoreFailed(false);
    try {
      const page = await cloudRepo.queue(undefined, next);
      setItems((current) => [...current, ...page.items]);
      setNext(page.next_cursor);
    } catch {
      setMoreFailed(true);
    } finally {
      setLoadingMore(false);
    }
  }, [next, loadingMore]);

  /** Moves a request; the row shows the answer. Rejects with the API's error. */
  const setStatus = useCallback(
    async (id: string, input: InstanceStatusInput) => {
      const updated = await cloudRepo.setStatus(id, input);
      setItems((current) => current.map((r) => (r.id === id ? updated : r)));
    },
    [],
  );

  return {
    items,
    hasMore: next !== null,
    loading,
    loadingMore,
    moreFailed,
    error,
    forbidden,
    reload,
    more,
    setStatus,
  };
}
