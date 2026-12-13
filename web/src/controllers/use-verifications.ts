"use client";

// The staff queue of press and buyer verification requests: one list per kind
// and state, and the decision that tells the applicant.
import { useCallback, useState } from "react";
import type {
  VerificationDecision,
  VerificationKind,
  VerificationQueueItem,
  VerificationQueueState,
} from "@/models/entities/trade";
import { verificationsRepo } from "@/models/repositories/trade-repo";
import { useLoad } from "./use-load";

export function useVerificationQueue(
  kind: VerificationKind,
  state: VerificationQueueState,
) {
  const {
    state: load,
    update,
    reload,
  } = useLoad(
    () => verificationsRepo.list(kind, state),
    `verifications-${kind}-${state}`,
  );
  const [loadingMore, setLoadingMore] = useState(false);
  const [moreFailed, setMoreFailed] = useState(false);
  const page = load.status === "ready" ? load.data : null;
  const next = page?.next_cursor ?? null;

  /** Reads the next page onto the list; a failure leaves what is shown. */
  const more = useCallback(async () => {
    if (!next || loadingMore) return;
    setLoadingMore(true);
    setMoreFailed(false);
    try {
      const read = await verificationsRepo.list(kind, state, next);
      update((current) => ({
        items: [...current.items, ...read.items],
        next_cursor: read.next_cursor,
      }));
    } catch {
      setMoreFailed(true);
    } finally {
      setLoadingMore(false);
    }
  }, [kind, state, next, update, loadingMore]);

  /** Decides one request. The row leaves a pending list; rejects with the API's error. */
  const decide = useCallback(
    async (
      item: VerificationQueueItem,
      decision: VerificationDecision,
      note: string,
    ) => {
      const decided = await verificationsRepo.decide(
        item.kind,
        item.person.username,
        decision,
        note,
      );
      update((current) => ({
        ...current,
        items:
          state === "pending"
            ? current.items.filter(
                (row) => row.person.username !== item.person.username,
              )
            : current.items.map((row) =>
                row.person.username === item.person.username ? decided : row,
              ),
      }));
      return decided;
    },
    [state, update],
  );

  return {
    items: page?.items ?? [],
    hasMore: next !== null,
    loading: load.status === "loading",
    loadingMore,
    moreFailed,
    error:
      load.status === "error" ||
      (load.status === "denied" && load.reason === "not_found"),
    forbidden: load.status === "denied" && load.reason !== "not_found",
    reload,
    more,
    decide,
  };
}
