"use client";

// The pages after the first, for a list whose first page a controller reads
// itself: start() takes the first page's cursor, loadMore() reads the next
// page and hands its rows to append(), and a failed page waits for a retry.
import { useCallback, useEffect, useRef, useState } from "react";
import type { Page } from "@/lib/api";

/** What a list's footer needs to ask for more. */
export interface MorePagesView {
  hasMore: boolean;
  loadingMore: boolean;
  loadMoreFailed: boolean;
  loadMore: () => void;
}

export interface MorePages extends MorePagesView {
  /** Takes the cursor the first page answered with (null: nothing more). */
  start: (next: string | null | undefined) => void;
}

export function useMorePages<T>(
  read: (cursor: string) => Promise<Page<T>>,
  append: (items: T[]) => void,
): MorePages {
  const [state, setState] = useState<{
    next: string | null;
    loading: boolean;
    failed: boolean;
  }>({ next: null, loading: false, failed: false });
  const busy = useRef(false);
  const epoch = useRef(0);
  const readRef = useRef(read);
  const appendRef = useRef(append);
  useEffect(() => {
    readRef.current = read;
    appendRef.current = append;
  });

  const start = useCallback((next: string | null | undefined) => {
    epoch.current += 1;
    busy.current = false;
    setState({ next: next ?? null, loading: false, failed: false });
  }, []);

  const { next } = state;
  const loadMore = useCallback(() => {
    if (next === null || busy.current) return;
    busy.current = true;
    const mine = epoch.current;
    setState((s) => ({ ...s, loading: true, failed: false }));
    readRef.current(next).then(
      (page) => {
        if (mine !== epoch.current) return;
        busy.current = false;
        appendRef.current(page.items);
        setState({
          next: page.next_cursor ?? null,
          loading: false,
          failed: false,
        });
      },
      () => {
        if (mine !== epoch.current) return;
        busy.current = false;
        setState((s) => ({ ...s, loading: false, failed: true }));
      },
    );
  }, [next]);

  return {
    hasMore: state.next !== null,
    loadingMore: state.loading,
    loadMoreFailed: state.failed,
    start,
    loadMore,
  };
}
