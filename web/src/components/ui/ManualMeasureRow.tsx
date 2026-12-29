"use client";

// ManualMeasureRow — design.md §8.2 (capture kit row, web-relevant for
// vault manual entry): tape-measure slider + numeric field + cm/in toggle ·
// state default / active / error (MI-13). Value changes animate the
// caller's sparkline preview via onChange.
import { RangeInput } from "@/components/ui/Input";
import { N_, tNow, translateMarked } from "@/i18n/marker";
import clsx from "clsx";
import { CM_PER_IN } from "@/lib/format";
import { Input, type MeasureUnit } from "./Input";
import { useT } from "@/i18n/I18nProvider";

export interface ManualMeasureRowProps {
  /** Measurement name, e.g. "shoulder" — label renders humanized. */
  name: string;
  valueCm: number | null;
  onChange: (valueCm: number | null) => void;
  unit: MeasureUnit;
  onUnitChange: (unit: MeasureUnit) => void;
  /** Sanity range (flows/vault.md §2) for the slider + validation. */
  min?: number;
  max?: number;
  error?: string;
  active?: boolean;
  className?: string;
}

/**
 * Sentence-case label from a snake_case measure name — the canvas idiom
 * ("Shoulder", "Shoulder to bust point"), A-10. Title-casing every
 * word was a web-only divergence.
 */
const english = (name: string): string => {
  const words = name.split("_").join(" ");
  return (words[0]?.toUpperCase() ?? "") + words.slice(1);
};

// Every measurement the API names, so its label has catalog text.
[
  "biceps",
  "bust",
  "bust_span",
  "chest",
  "gown_length",
  "half_length",
  "hip",
  "knee",
  "neck",
  "shin",
  "shoulder",
  "shoulder_to_bust_point",
  "shoulder_to_under_bust",
  "shoulder_to_waist",
  "skirt_length",
  "sleeve_length",
  "sleeve_width",
  "thigh",
  "top_length",
  "trouser_inseam",
  "trouser_length",
  "under_bust",
  "waist",
  "waist_to_knee",
  "height",
  "weight",
  "inseam",
  "arm_length",
  "back_length",
].forEach((name) => N_(english(name)));

export function humanizeMeasureName(name: string): string {
  return translateMarked(english(name));
}

/** A value's label. A length taken to the floor says so, or a tailor cuts it as the finished length. */
export function measureLabel(m: { name: string; to_floor?: boolean }): string {
  const name = humanizeMeasureName(m.name);
  return m.to_floor ? tNow("{name}, to the floor", { name }) : name;
}

export function ManualMeasureRow({
  name,
  valueCm,
  onChange,
  unit,
  onUnitChange,
  min = 10,
  max = 200,
  error,
  active = false,
  className,
}: ManualMeasureRowProps) {
  const t = useT();
  const display =
    valueCm === null
      ? ""
      : unit === "cm"
        ? String(Math.round(valueCm * 10) / 10)
        : String(Math.round((valueCm / CM_PER_IN) * 10) / 10);

  const parse = (raw: string): number | null => {
    if (raw.trim() === "") return null;
    const num = Number(raw);
    if (!Number.isFinite(num)) return valueCm;
    return unit === "cm" ? num : num * CM_PER_IN;
  };

  return (
    <div
      data-state={error ? "error" : active ? "active" : "default"}
      className={clsx(
        "flex flex-col gap-2 rounded-card border p-4 transition-colors duration-120 ease-standard",
        error
          ? "border-error"
          : active
            ? "border-accent-start"
            : "border-border",
        "motion-reduce:transition-none",
        className,
      )}
    >
      <div className="flex items-center justify-between gap-3">
        <span className="text-body font-semibold text-text">
          {humanizeMeasureName(name)}
        </span>
        <Input
          kind="numeric"
          aria-label={t("{name} value", { name: humanizeMeasureName(name) })}
          value={display}
          onChange={(e) => onChange(parse(e.target.value))}
          unit={unit}
          onUnitChange={onUnitChange}
          className="w-36"
          error={undefined}
        />
      </div>
      {/* tape-measure ruler (Figma 66:695): visible tick marks under a
          transparent track, accent-dot thumb */}
      <div className="relative h-6">
        <div
          aria-hidden
          className="pointer-events-none absolute inset-x-1 top-1/2 flex -translate-y-1/2 items-end justify-between"
        >
          {Array.from({ length: 41 }).map((_, i) => (
            <span
              key={i}
              className={clsx(
                "w-px bg-text-2/60",
                i % 5 === 0 ? "h-3" : "h-1.5",
              )}
            />
          ))}
        </div>
        <RangeInput
          aria-label={t("{name} slider", { name: humanizeMeasureName(name) })}
          min={min}
          max={max}
          step={0.5}
          value={valueCm ?? min}
          onChange={(e) => onChange(Number(e.target.value))}
          className="tape-slider absolute inset-0 w-full"
        />
      </div>
      {error ? <p className="text-micro text-error">{error}</p> : null}
    </div>
  );
}
