"use client";

// PagedFooter — the end of a cursor-paged list. An invisible sentinel asks
// for the next page while it is still about one screen away; the page's own
// skeleton rows or tiles show while that page loads and Try Again after a
// failure. Nothing shows at the end of the list.
import clsx from "clsx";
import { useEffect, useRef, type ReactNode } from "react";
import { Button } from "./Button";
import { useT } from "@/i18n/I18nProvider";
import { PREFETCH_MARGIN, scrollParent } from "@/lib/scroll-parent";

export interface PagedFooterProps {
  hasMore: boolean;
  loading: boolean;
  failed: boolean;
  onLoadMore: () => void;
  /** The next page's placeholders in the list's own layout (rows, cards or tiles), shown while it loads. */
  skeleton: ReactNode;
  /** How many rows are shown; a new page re-arms the sentinel if it is still near. */
  count?: number;
  /** Where the sentinel sits: the end of the rows, or above the first row of a thread. */
  edge?: "end" | "start";
  className?: string;
  testId?: string;
}

export function PagedFooter({
  hasMore,
  loading,
  failed,
  onLoadMore,
  skeleton,
  count = 0,
  edge = "end",
  className,
  testId = "paged-footer",
}: PagedFooterProps) {
  const t = useT();
  const sentinel = useRef<HTMLDivElement>(null);
  const loadRef = useRef(onLoadMore);
  useEffect(() => {
    loadRef.current = onLoadMore;
  });
  const armed = hasMore && !loading && !failed;

  useEffect(() => {
    const el = sentinel.current;
    if (!el || !armed || typeof IntersectionObserver === "undefined") return;
    const observer = new IntersectionObserver(
      (entries) => {
        if (entries.some((entry) => entry.isIntersecting)) loadRef.current();
      },
      {
        root: scrollParent(el),
        rootMargin:
          edge === "start"
            ? `${PREFETCH_MARGIN} 0px 0px 0px`
            : `0px 0px ${PREFETCH_MARGIN} 0px`,
      },
    );
    observer.observe(el);
    return () => observer.disconnect();
  }, [armed, count, edge]);

  if (!hasMore && !loading && !failed) return null;
  const showSkeleton = loading && !failed;
  return (
    <div
      ref={sentinel}
      data-testid={testId}
      className={clsx(
        showSkeleton
          ? "flex flex-col"
          : "flex min-h-12 items-center justify-center py-3",
        className,
      )}
    >
      {failed ? (
        <Button
          kind="secondary"
          size="sm"
          type="button"
          onClick={onLoadMore}
          data-testid={`${testId}-retry`}
        >
          {t("Try Again")}
        </Button>
      ) : loading ? (
        <div data-testid={`${testId}-skeleton`} aria-busy="true">
          {skeleton}
        </div>
      ) : null}
    </div>
  );
}
