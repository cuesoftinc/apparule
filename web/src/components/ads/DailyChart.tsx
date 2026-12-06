"use client";

// Daily Chart (Figma): seven day bars, Monday first, the peak day filled.
// Bespoke bars from the token layer; no chart library (component-reuse policy).
import clsx from "clsx";

const DAYS = ["M", "T", "W", "T", "F", "S", "S"];

export function DailyChart({
  values,
  dayLabels,
  className,
}: {
  /** Reach per day, seven values. */
  values: number[];
  /** "Fri 4 Dec" for each value, for the labels and the summary line. */
  dayLabels?: string[];
  className?: string;
}) {
  const max = Math.max(0, ...values);
  const peak = max > 0 ? values.indexOf(max) : -1;
  return (
    <div
      role="img"
      aria-label={
        max > 0
          ? `Reach per day, highest ${max} people on ${dayLabels?.[peak] ?? DAYS[peak]}`
          : "No reach yet"
      }
      data-testid="daily-chart"
      className={clsx("flex flex-col gap-3", className)}
    >
      <div className="flex h-[130px] items-end justify-around max-[767px]:h-[180px]">
        {DAYS.map((day, i) => {
          const value = values[i] ?? 0;
          const height = max > 0 ? Math.max(8, (value / max) * 100) : 0;
          return (
            <span key={i} className="flex h-full flex-col justify-end">
              <span
                data-peak={i === peak || undefined}
                className={clsx(
                  "block w-6 rounded-[8px] max-[767px]:w-9",
                  max === 0
                    ? "h-0.5 w-5 rounded-pill bg-border"
                    : i === peak
                      ? "bg-accent"
                      : "bg-accent-tint",
                )}
                style={max === 0 ? undefined : { height: `${height}%` }}
              />
            </span>
          );
        })}
      </div>
      <div
        aria-hidden
        className="flex justify-around text-caption text-text-2"
      >
        {DAYS.map((day, i) => (
          <span key={i} className="w-6 text-center max-[767px]:w-9">
            {day}
          </span>
        ))}
      </div>
    </div>
  );
}
