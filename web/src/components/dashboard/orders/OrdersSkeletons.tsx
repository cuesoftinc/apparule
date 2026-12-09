"use client";

// Loading layouts that mirror the loaded Orders panes (Figma Web 06).
import clsx from "clsx";
import { useT } from "@/i18n/I18nProvider";

/** One skeleton block in the Figma skeleton grey, with the shared shimmer. */
function Bone({ className }: { className?: string }) {
  return (
    <div
      aria-hidden="true"
      className={clsx(
        "relative overflow-hidden bg-border",
        "after:absolute after:inset-0 after:-translate-x-full after:bg-gradient-to-r after:from-transparent after:via-white/8 after:to-transparent",
        "after:animate-[shimmer_1.2s_linear_infinite] motion-reduce:after:animate-none",
        className,
      )}
    />
  );
}

/** One card as RequestCard draws it: the 64 px picture and three lines. */
function CardBone({ widths }: { widths: [string, string, string] }) {
  return (
    <div className="flex gap-3 rounded-2xl p-4 md:bg-bg-elev">
      <Bone className="size-16 shrink-0 rounded-card" />
      <div className="flex flex-1 flex-col gap-2 pt-1">
        {widths.map((w) => (
          <Bone key={w} className={`h-3 max-w-full rounded-pill ${w}`} />
        ))}
      </div>
    </div>
  );
}

/**
 * Three cards. From 744 they sit where the loaded list puts its cards: no
 * row padding, 8 px apart, on the card's own surface.
 */
export function OrdersListSkeleton() {
  const t = useT();
  return (
    <div
      role="status"
      aria-busy="true"
      aria-label={t("Loading")}
      data-testid="orders-list-skeleton"
      className="flex flex-col md:gap-2"
    >
      {Array.from({ length: 3 }, (_, i) => (
        <div key={i} className="px-4 py-2 md:p-0">
          <CardBone widths={["w-[128px]", "w-[86px]", "w-[56px]"]} />
        </div>
      ))}
    </div>
  );
}

export { Bone };

/** A text line's box at its line height, holding a bone of the given width. */
function LineBone({ line, bone }: { line: string; bone: string }) {
  return (
    <span className={clsx("flex items-center", line)}>
      <Bone className={clsx("h-3 rounded-pill", bone)} />
    </span>
  );
}

/**
 * The order pane's body: summary card, status notice, the Progress heading
 * and six timeline rows, each where OrderDetailPane draws it: the notice's
 * title and line at their line heights (NoticeRow), each row on the loaded
 * 48 px pitch (OrderTimelineRow: the dot, its 28 px connector, the label and
 * time lines), the last row with no connector.
 */
export function OrderDetailSkeleton() {
  const t = useT();
  const rows = 6;
  return (
    <div
      role="status"
      aria-busy="true"
      aria-label={t("Loading")}
      data-testid="order-detail-skeleton"
      className="flex flex-col"
    >
      <div className="px-4 py-2 md:-mx-4 md:px-0">
        <CardBone widths={["w-[160px]", "w-[110px]", "w-[70px]"]} />
      </div>
      <div className="px-4 py-1 md:px-0">
        <div className="flex items-center gap-3 border-b border-border px-4 py-2.5 md:px-0">
          <Bone className="size-6 shrink-0 rounded-pill" />
          <div className="flex min-w-0 flex-1 flex-col gap-0.5">
            <LineBone line="h-5" bone="w-[120px] max-w-full" />
            <LineBone line="h-4" bone="w-[200px] max-w-full" />
          </div>
        </div>
      </div>
      <div className="px-4 pb-3 pt-4 md:px-0">
        <span className="flex h-5 items-center">
          <Bone className="h-3.5 w-20 rounded-pill" />
        </span>
      </div>
      <div className="flex flex-col px-4 md:px-0">
        {Array.from({ length: rows }, (_, i) => (
          <div key={i} className="flex gap-3">
            <div className="flex flex-col items-center gap-1">
              <Bone className="mt-1 size-3 shrink-0 rounded-pill" />
              {i < rows - 1 ? (
                <span className="min-h-7 w-0.5 flex-1 bg-border/40" />
              ) : null}
            </div>
            <div className="flex min-w-0 flex-1 flex-col gap-0.5 pb-2 pe-4">
              <LineBone line="h-5" bone="w-[90px]" />
              <LineBone line="h-4" bone="w-[60px]" />
            </div>
          </div>
        ))}
      </div>
    </div>
  );
}

/** The order's own action button while it loads (OrderPane's footer). */
export function OrderActionSkeleton() {
  return <Bone className="h-[52px] w-full rounded-card" />;
}
