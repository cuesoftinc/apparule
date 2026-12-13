"use client";

// Wholesale orders and samples (R122): the buyer's order and sample requests
// and line sheet export, the lists both sides read, and the designer's
// decisions. No payment is taken or shown here.
import { useCallback, useState } from "react";
import { ApiError } from "@/lib/api";
import { saveBlob } from "@/lib/download";
import type {
  OrderAcceptInput,
  OrderLineInput,
  SampleRequest,
  WholesaleOrder,
} from "@/models/entities/trade";
import { wholesaleRepo } from "@/models/repositories/trade-repo";
import { useLoad } from "./use-load";

/** The numbers a 422 below_minimum carries: for a look, or for the whole order. */
export interface BelowMinimum {
  post_id?: string;
  min_units?: number;
  min_order_units?: number;
  min_order_minor?: number;
  total_units?: number;
  total_minor?: number;
}

export function belowMinimumOf(error: unknown): BelowMinimum | null {
  if (
    error instanceof ApiError &&
    error.status === 422 &&
    error.details?.reason === "below_minimum"
  ) {
    return error.details as BelowMinimum;
  }
  return null;
}

/** One action at a time: busy while it runs, the refusal kept for the screen to word. */
function useAction() {
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<ApiError | Error | null>(null);
  const run = useCallback(
    async <T>(
      action: () => Promise<T>,
      onError?: (failure: unknown) => void,
    ) => {
      setBusy(true);
      setError(null);
      try {
        return await action();
      } catch (failure) {
        setError(failure instanceof Error ? failure : new Error("failed"));
        onError?.(failure);
        return null;
      } finally {
        setBusy(false);
      }
    },
    [],
  );
  return { busy, error, run, clear: () => setError(null) };
}

/** The buyer's side of one designer's collection. */
export function useWholesaleBuying(username: string) {
  const action = useAction();
  return {
    busy: action.busy,
    error: action.error,
    clear: action.clear,
    placeOrder: (note: string, lines: OrderLineInput[]) =>
      action.run(() => wholesaleRepo.placeOrder(username, { note, lines })),
    requestSample: (postId: string, sizeLabel: string, note: string) =>
      action.run(() =>
        wholesaleRepo.requestSample(username, {
          post_id: postId,
          size_label: sizeLabel,
          note,
        }),
      ),
    exportLineSheet: () =>
      action.run(async () => {
        const file = await wholesaleRepo.lineSheet(username);
        saveBlob(file, `line-sheet-${username}.csv`);
        return true;
      }),
  };
}

const PAGE_LIMIT = 10;

/** A cursor-paged list that reads the first page and then more on request. */
function usePaged<T>(
  key: string,
  read: (
    cursor?: string,
  ) => Promise<{ items: T[]; next_cursor: string | null }>,
) {
  const { state, update, reload } = useLoad(() => read(), key);
  const [loadingMore, setLoadingMore] = useState(false);
  const [moreFailed, setMoreFailed] = useState(false);
  const page = state.status === "ready" ? state.data : null;
  const next = page?.next_cursor ?? null;
  const more = useCallback(async () => {
    if (!next || loadingMore) return;
    setLoadingMore(true);
    setMoreFailed(false);
    try {
      const more = await read(next);
      update((current) => ({
        items: [...current.items, ...more.items],
        next_cursor: more.next_cursor,
      }));
    } catch {
      setMoreFailed(true);
    } finally {
      setLoadingMore(false);
    }
    // read is a fresh closure each render and always asks for the same list
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [next, update, loadingMore]);
  return {
    items: page?.items ?? [],
    status: (state.status === "loading"
      ? "loading"
      : state.status === "ready"
        ? "ready"
        : "error") as "loading" | "ready" | "error",
    hasMore: next !== null,
    loadingMore,
    moreFailed,
    more,
    reload,
  };
}

/** Orders on both sides: the ones the account placed and the ones sent to it. */
export function useWholesaleOrders() {
  return usePaged<WholesaleOrder>("wholesale-orders", (cursor) =>
    wholesaleRepo.orders(undefined, undefined, cursor),
  );
}

export function useSampleRequests() {
  return usePaged<SampleRequest>("sample-requests", (cursor) =>
    wholesaleRepo.samples(undefined, undefined, cursor),
  );
}

/** One order, and what each side may do to it. A moved-on order is read again. */
export function useWholesaleOrder(id: string) {
  const { state, update, reload } = useLoad(
    () => wholesaleRepo.order(id),
    `wholesale-order-${id}`,
  );
  const action = useAction();
  const move = async (change: () => Promise<WholesaleOrder>) => {
    const saved = await action.run(change, (failure) => {
      if (failure instanceof ApiError && failure.status === 409) reload();
    });
    if (saved) update(() => saved);
    return saved !== null;
  };
  return {
    state,
    reload,
    busy: action.busy,
    error: action.error,
    clear: action.clear,
    accept: (body: OrderAcceptInput) =>
      move(() => wholesaleRepo.acceptOrder(id, body)),
    decline: (note: string) => move(() => wholesaleRepo.declineOrder(id, note)),
    cancel: () => move(() => wholesaleRepo.cancelOrder(id)),
    fulfill: () => move(() => wholesaleRepo.fulfillOrder(id)),
  };
}

/**
 * One sample request. The API lists requests and has no read of one, so the
 * lists are paged until it is found.
 */
export function useSampleRequest(id: string) {
  const { state, update, reload } = useLoad(async () => {
    let cursor: string | undefined;
    for (let page = 0; page < PAGE_LIMIT; page++) {
      const read = await wholesaleRepo.samples(undefined, undefined, cursor);
      const found = read.items.find((s) => s.id === id);
      if (found) return found;
      if (!read.next_cursor) break;
      cursor = read.next_cursor;
    }
    throw new ApiError("not_found", "Not found", 404);
  }, `sample-request-${id}`);
  const action = useAction();
  const decide = async (kind: "approve" | "decline" | "ship", note: string) => {
    const saved = await action.run(
      () => wholesaleRepo.decideSample(id, kind, note),
      (failure) => {
        if (failure instanceof ApiError && failure.status === 409) reload();
      },
    );
    if (saved) update(() => saved);
    return saved !== null;
  };
  return {
    state,
    reload,
    busy: action.busy,
    error: action.error,
    clear: action.clear,
    approve: (note: string) => decide("approve", note),
    decline: (note: string) => decide("decline", note),
    ship: (note: string) => decide("ship", note),
  };
}
