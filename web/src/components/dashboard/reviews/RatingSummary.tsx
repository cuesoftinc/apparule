"use client";

// RatingSummary — the average, the count and how many gave each star count.
import type { RatingSummary as Rating } from "@/models";
import { Bone } from "@/components/ui/Skeleton";
import { Stars } from "./Stars";
import { useT } from "@/i18n/I18nProvider";

export const reviewCountLabel = (count: number) =>
  `${count} ${count === 1 ? "Review" : "Reviews"}`;

export function RatingSummary({ rating }: { rating: Rating }) {
  const t = useT();
  return (
    <section
      data-testid="rating-summary"
      aria-label={t("Rating")}
      className="flex items-center gap-5 border-b border-border pb-4"
    >
      <div className="flex w-24 shrink-0 flex-col items-center gap-1">
        <span className="tnum font-display text-display font-bold text-text">
          {rating.count > 0 ? rating.average.toFixed(1) : "–"}
        </span>
        <Stars value={rating.average} />
        <span className="text-caption text-text-2">
          {reviewCountLabel(rating.count)}
        </span>
      </div>
      <ul
        className="flex min-w-0 flex-1 flex-col gap-1"
        aria-label={t("Stars")}
      >
        {[5, 4, 3, 2, 1].map((n) => {
          const count = rating.stars[n - 1] ?? 0;
          const share = rating.count ? (count / rating.count) * 100 : 0;
          return (
            <li key={n} className="flex items-center gap-2 text-caption">
              <span className="tnum w-3 text-text-2">{n}</span>
              <span className="h-1.5 flex-1 overflow-hidden rounded-pill bg-border/60">
                <span
                  className="block h-full rounded-pill bg-warn"
                  style={{ width: `${share}%` }}
                />
              </span>
              <span className="tnum w-6 text-end text-text-2">{count}</span>
            </li>
          );
        })}
      </ul>
    </section>
  );
}

export function RatingSummarySkeleton() {
  return (
    <div
      aria-hidden
      className="flex items-center gap-5 border-b border-border pb-4"
    >
      <div className="flex w-24 shrink-0 flex-col items-center gap-1">
        <Bone className="h-9 w-14 rounded-pill" />
        <Bone className="h-4 w-20 rounded-pill" />
        <Bone className="h-3 w-16 rounded-pill" />
      </div>
      <div className="flex flex-1 flex-col gap-2">
        {[0, 1, 2, 3, 4].map((i) => (
          <Bone key={i} className="h-1.5 w-full rounded-pill" />
        ))}
      </div>
    </div>
  );
}
