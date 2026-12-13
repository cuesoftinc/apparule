"use client";

// A screen's list read in cursor pages: the same load states as useLoad
// (loading, ready, error, denied) plus `more`, which a PagedFooter calls as
// the end of the list scrolls into view.
import { useCallback, useEffect, useRef } from "react";
import type { Page } from "@/lib/api";
import { useLoad } from "./use-load";
import { useMorePages } from "./use-more-pages";

function defaultIdOf(item: unknown): string {
  return String((item as { id?: unknown }).id);
}

export function usePagedLoad<T>(
  read: (cursor?: string) => Promise<Page<T>>,
  key = "",
  idOf: (item: T) => string = defaultIdOf,
) {
  const readRef = useRef(read);
  const idRef = useRef(idOf);
  const appendRef = useRef<(items: T[]) => void>(() => undefined);
  useEffect(() => {
    readRef.current = read;
    idRef.current = idOf;
  });
  const more = useMorePages<T>(
    (cursor) => readRef.current(cursor),
    (items) => appendRef.current(items),
  );
  const { start } = more;
  const { state, update, reload } = useLoad<T[]>(async () => {
    const page = await readRef.current();
    start(page.next_cursor);
    return page.items;
  }, key);
  useEffect(() => {
    appendRef.current = (items) =>
      update((rows) => {
        const ids = new Set(rows.map(idRef.current));
        return [...rows, ...items.filter((i) => !ids.has(idRef.current(i)))];
      });
  }, [update]);
  const patch = useCallback(
    (change: (rows: T[]) => T[]) => update(change),
    [update],
  );
  return { state, update: patch, reload, more };
}
