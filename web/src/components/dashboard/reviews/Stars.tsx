"use client";

// Stars — a rating from 1 to 5: the read-only row, and the picker the review
// form uses (five radio buttons, pointer cursor, visible focus ring).
import { Pressable } from "@/components/ui/Pressable";
import clsx from "clsx";
import { Star } from "lucide-react";
import { useT } from "@/i18n/I18nProvider";

export function Stars({
  value,
  size = 16,
  className,
}: {
  value: number;
  size?: number;
  className?: string;
}) {
  const t = useT();
  return (
    <span
      role="img"
      aria-label={t("{rating} out of 5 stars", { rating: value })}
      className={clsx("inline-flex items-center gap-0.5", className)}
    >
      {[1, 2, 3, 4, 5].map((n) => (
        <Star
          key={n}
          size={size}
          aria-hidden
          className={
            n <= Math.round(value)
              ? "fill-warn text-warn"
              : "fill-transparent text-text-2/50"
          }
        />
      ))}
    </span>
  );
}

const WORDS = ["Poor", "Fair", "Good", "Very Good", "Excellent"];

export function StarPicker({
  value,
  onChange,
}: {
  value: number;
  onChange: (rating: number) => void;
}) {
  const t = useT();
  return (
    <div className="flex flex-col gap-1">
      <div
        role="radiogroup"
        aria-label={t("Rating")}
        className="flex items-center gap-1"
      >
        {[1, 2, 3, 4, 5].map((n) => (
          <Pressable
            key={n}
            type="button"
            role="radio"
            aria-checked={value === n}
            aria-label={`${n} ${n === 1 ? "star" : "stars"}`}
            onClick={() => onChange(n)}
            className="grid size-11 cursor-pointer place-items-center rounded-pill transition-colors duration-120 ease-standard hover:bg-hover active:bg-pressed focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-accent-start motion-reduce:transition-none"
          >
            <Star
              size={28}
              aria-hidden
              className={
                n <= value
                  ? "fill-warn text-warn"
                  : "fill-transparent text-text-2/60"
              }
            />
          </Pressable>
        ))}
      </div>
      <span className="text-caption text-text-2" aria-live="polite">
        {value > 0 ? WORDS[value - 1] : t("Tap a star to rate")}
      </span>
    </div>
  );
}
