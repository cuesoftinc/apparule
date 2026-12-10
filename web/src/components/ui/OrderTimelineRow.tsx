"use client";

// OrderTimelineRow — design.md §8.2b: dot done / current (pulse 1→1.06→1) /
// pending / terminal-error · connector drawn / undrawn (MI-14: the dot
// draws its connector line over 400ms) · label + timestamp.
import clsx from "clsx";
import { format } from "date-fns";
import { useT } from "@/i18n/I18nProvider";

export type TimelineDot = "done" | "current" | "pending" | "terminal-error";

export interface OrderTimelineRowProps {
  dot: TimelineDot;
  /** Connector below the dot: drawn / undrawn; last row renders none. */
  connector?: "drawn" | "undrawn" | "none";
  label: string;
  timestamp?: string | null;
  className?: string;
}

export function OrderTimelineRow({
  dot,
  connector = "none",
  label,
  timestamp,
  className,
}: OrderTimelineRowProps) {
  const t = useT();
  return (
    <div
      data-dot={dot}
      data-connector={connector}
      className={clsx("flex gap-3", className)}
    >
      {/* Figma Timeline Step: 12 px dot, 2 px line of at least 28 px */}
      <div className="flex flex-col items-center gap-1">
        <span
          className={clsx(
            "mt-1 size-3 shrink-0 rounded-pill",
            dot === "done" && "bg-success",
            dot === "current" &&
              "bg-accent animate-[status-pulse_1.2s_var(--ap-ease-standard)_infinite] motion-reduce:animate-none",
            dot === "pending" && "border-2 border-line-strong bg-bg",
            dot === "terminal-error" && "bg-error",
          )}
        />
        {connector !== "none" ? (
          <span
            data-testid="connector"
            className={clsx(
              "min-h-7 w-0.5 flex-1 origin-top",
              connector === "drawn"
                ? "bg-border animate-[draw-line_400ms_var(--ap-ease-standard)] motion-reduce:animate-none"
                : "bg-border/40",
            )}
          />
        ) : null}
      </div>
      <div className="flex min-w-0 flex-1 flex-col gap-0.5 pb-2 pe-4">
        <span
          className={clsx(
            "text-body",
            dot === "current" && "font-semibold text-text",
            dot === "pending" && "text-text-2",
            (dot === "done" || dot === "terminal-error") && "text-text",
          )}
        >
          {label}
        </span>
        {timestamp ? (
          // suppressHydrationWarning: render-time timestamps may differ
          // between server and client by design
          <time
            dateTime={timestamp}
            suppressHydrationWarning
            className="tnum text-micro text-text-2"
          >
            {format(new Date(timestamp), "MMM d, HH:mm")}
          </time>
        ) : dot === "pending" ? (
          <span className="text-micro text-text-2">{t("Pending")}</span>
        ) : null}
      </div>
    </div>
  );
}
