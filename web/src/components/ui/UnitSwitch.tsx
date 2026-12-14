"use client";

// UnitSwitch — the ft in and cm choice: two chips, exactly one selected.
// The height rows of Settings and both vault height dialogs use it.
import { Chip } from "./Chip";
import { useT } from "@/i18n/I18nProvider";
import type { UnitSystem } from "@/lib/height";

export function UnitSwitch({
  system,
  onChange,
  className,
}: {
  system: UnitSystem;
  onChange: (system: UnitSystem) => void;
  className?: string;
}) {
  const t = useT();
  return (
    <div
      role="radiogroup"
      aria-label={t("Height Unit")}
      className={className ?? "flex gap-1"}
    >
      {(
        [
          ["imperial", "ft in"],
          ["metric", "cm"],
        ] as const
      ).map(([value, label]) => (
        <Chip
          key={value}
          kind={system === value ? "selected" : "default"}
          label={label}
          role="radio"
          aria-checked={system === value}
          aria-pressed={undefined}
          onClick={() => onChange(value)}
        />
      ))}
    </div>
  );
}
