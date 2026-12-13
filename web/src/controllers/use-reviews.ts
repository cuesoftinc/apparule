"use client";

// Reviews controller (R48): the reviews of one designer or one look with
// their average and count, and the shopper's and designer's actions.
import { useCallback, useEffect, useRef, useState } from "react";
import type { Review, ReviewPage } from "@/models";
import { reviewsRepo } from "@/models/repositories/reviews-repo";

export type ReviewScope =
  { kind: "designer"; username: string } | { kind: "post"; id: string };

const read = (scope: ReviewScope, cursor?: string) =>
  scope.kind === "designer"
    ? reviewsRepo.ofDesigner(scope.username, cursor)
    : reviewsRepo.ofPost(scope.id, cursor);

export function useReviews(scope: ReviewScope | null) {
  const [page, setPage] = useState<ReviewPage | null>(null);
  const [loading, setLoading] = useState(scope !== null);
  const [failed, setFailed] = useState(false);
  const [moreBusy, setMoreBusy] = useState(false);
  const [moreFailed, setMoreFailed] = useState(false);
  const latest = useRef(0);
  const key = scope === null ? "" : JSON.stringify(scope);

  const load = useCallback(() => {
    if (!key) return Promise.resolve();
    const ticket = ++latest.current;
    return read(JSON.parse(key) as ReviewScope).then(
      (next) => {
        if (ticket !== latest.current) return;
        setPage(next);
        setFailed(false);
        setLoading(false);
      },
      () => {
        if (ticket !== latest.current) return;
        setFailed(true);
        setLoading(false);
      },
    );
  }, [key]);

  useEffect(() => {
    void load();
  }, [load]);

  const reload = useCallback(() => {
    setLoading(true);
    setFailed(false);
    return load();
  }, [load]);

  const more = useCallback(async () => {
    if (!scope || !page?.next_cursor || moreBusy) return;
    setMoreBusy(true);
    setMoreFailed(false);
    try {
      const next = await read(scope, page.next_cursor);
      setPage({ ...next, items: [...page.items, ...next.items] });
    } catch {
      setMoreFailed(true);
    } finally {
      setMoreBusy(false);
    }
  }, [scope, page, moreBusy]);

  /** The designer's reply, shown at once. */
  const reply = useCallback(async (reviewId: string, body: string) => {
    const updated: Review = await reviewsRepo.reply(reviewId, body);
    setPage((current) =>
      current
        ? {
            ...current,
            items: current.items.map((r) => (r.id === reviewId ? updated : r)),
          }
        : current,
    );
    return updated;
  }, []);

  return { page, loading, failed, moreBusy, moreFailed, reload, more, reply };
}
