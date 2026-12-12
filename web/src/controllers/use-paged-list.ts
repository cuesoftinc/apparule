"use client";

// The one cursor-paged list: page one on open, the next page as the end
// scrolls into view (PagedFooter calls loadMore), a retry for a failed page,
// and a quiet page-one refresh that keeps the pages already loaded.
import { useCallback, useEffect, useRef, useState } from "react";
import type { Page } from "@/lib/api";

export interface PagedListOptions<T> {
  /** What is asked for; a new key starts again at page one with the loading state. */
  key: string;
  fetchPage: (cursor: string | undefined) => Promise<Page<T>>;
  enabled?: boolean;
  idOf?: (item: T) => string;
  /** A refresh keeps what the screen already holds of a row (a read mark). */
  keep?: (fresh: T, held: T) => T;
}

export interface PagedList<T> {
  items: T[];
  /** The first page is in flight and nothing is shown yet. */
  loading: boolean;
  /** The first page failed. */
  error: boolean;
  hasMore: boolean;
  loadingMore: boolean;
  loadMoreFailed: boolean;
  /** Asks for the next page; one request at a time, and it also retries a failed page. */
  loadMore: () => void;
  /** Back to the loading state and page one. */
  reload: () => void;
  /** Reads page one again without a loading state; the pages loaded after it stay. */
  refresh: () => Promise<void>;
  setItems: (update: (items: T[]) => T[]) => void;
}

interface Slot<T> {
  key: string;
  items: T[];
  firstIds: Set<string>;
  next: string | null;
  failed: boolean;
  more: "idle" | "loading" | "failed";
}

const NO_ITEMS: never[] = [];

function defaultIdOf(item: unknown): string {
  return String((item as { id?: unknown }).id);
}

function mergeUnique<T>(base: T[], extra: T[], idOf: (item: T) => string) {
  const seen = new Set(base.map(idOf));
  const added = extra.filter((item) => {
    const id = idOf(item);
    if (seen.has(id)) return false;
    seen.add(id);
    return true;
  });
  return added.length === 0 ? base : [...base, ...added];
}

function firstSlot<T>(
  key: string,
  page: Page<T>,
  idOf: (item: T) => string,
): Slot<T> {
  return {
    key,
    items: page.items,
    firstIds: new Set(page.items.map(idOf)),
    next: page.next_cursor ?? null,
    failed: false,
    more: "idle",
  };
}

export function usePagedList<T>({
  key,
  fetchPage,
  enabled = true,
  idOf = defaultIdOf,
  keep,
}: PagedListOptions<T>): PagedList<T> {
  const [slot, setSlot] = useState<Slot<T> | null>(null);
  const [nonce, setNonce] = useState(0);
  const fetchRef = useRef(fetchPage);
  const idRef = useRef(idOf);
  const keepRef = useRef(keep);
  const moreFor = useRef<string | null>(null);
  useEffect(() => {
    fetchRef.current = fetchPage;
    idRef.current = idOf;
    keepRef.current = keep;
  });

  const fullKey = `${key}|${nonce}`;
  const current = slot?.key === fullKey ? slot : null;

  useEffect(() => {
    if (!enabled) return;
    let cancelled = false;
    fetchRef.current(undefined).then(
      (page) => {
        if (!cancelled) setSlot(firstSlot(fullKey, page, idRef.current));
      },
      () => {
        if (!cancelled) {
          setSlot({
            key: fullKey,
            items: [],
            firstIds: new Set(),
            next: null,
            failed: true,
            more: "idle",
          });
        }
      },
    );
    return () => {
      cancelled = true;
    };
  }, [fullKey, enabled]);

  const loadMore = useCallback(() => {
    if (!current || current.next === null || current.failed) return;
    if (current.more === "loading" || moreFor.current === fullKey) return;
    moreFor.current = fullKey;
    const cursor = current.next;
    setSlot((s) => (s?.key === fullKey ? { ...s, more: "loading" } : s));
    fetchRef.current(cursor).then(
      (page) => {
        if (moreFor.current === fullKey) moreFor.current = null;
        setSlot((s) =>
          s?.key === fullKey
            ? {
                ...s,
                items: mergeUnique(s.items, page.items, idRef.current),
                next: page.next_cursor ?? null,
                more: "idle",
              }
            : s,
        );
      },
      () => {
        if (moreFor.current === fullKey) moreFor.current = null;
        setSlot((s) => (s?.key === fullKey ? { ...s, more: "failed" } : s));
      },
    );
  }, [current, fullKey]);

  const reload = useCallback(() => setNonce((n) => n + 1), []);

  const refresh = useCallback(async () => {
    let page: Page<T>;
    try {
      page = await fetchRef.current(undefined);
    } catch {
      return;
    }
    setSlot((s) => {
      if (s?.key !== fullKey) return s;
      const idOfItem = idRef.current;
      if (s.failed) return firstSlot(fullKey, page, idOfItem);
      const held = new Map(s.items.map((item) => [idOfItem(item), item]));
      const fresh = keepRef.current
        ? page.items.map((item) => {
            const old = held.get(idOfItem(item));
            return old === undefined ? item : keepRef.current!(item, old);
          })
        : page.items;
      const tail = s.items.filter((item) => !s.firstIds.has(idOfItem(item)));
      return {
        ...s,
        items: mergeUnique(fresh, tail, idOfItem),
        firstIds: new Set(page.items.map(idOfItem)),
        next: tail.length === 0 ? (page.next_cursor ?? null) : s.next,
      };
    });
  }, [fullKey]);

  const setItems = useCallback(
    (update: (items: T[]) => T[]) =>
      setSlot((s) =>
        s?.key === fullKey ? { ...s, items: update(s.items) } : s,
      ),
    [fullKey],
  );

  return {
    items: current?.items ?? NO_ITEMS,
    loading: current === null,
    error: current?.failed === true,
    hasMore: current !== null && current.next !== null,
    loadingMore: current?.more === "loading",
    loadMoreFailed: current?.more === "failed",
    loadMore,
    reload,
    refresh,
    setItems,
  };
}
