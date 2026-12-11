"use client";

// Fabric (a designed Select) and colour (a swatch row) for Try On; picking
// either retints the garment live.
import { Pressable } from "@/components/ui/Pressable";
import clsx from "clsx";
import { Check } from "@/components/icons";
import { Select } from "@/components/ui/Select";
import type { ColourOption, FabricOption } from "@/lib/try-on-options";
import { tNow } from "@/i18n/marker";

export function FabricPicker({
  options,
  value,
  onChange,
}: {
  options: FabricOption[];
  value: string | undefined;
  onChange: (id: string) => void;
}) {
  return (
    <div data-slot="fabric" className="flex flex-col gap-2">
      <span className="text-micro font-semibold text-text-2">
        {tNow("Fabric")}
      </span>
      <Select
        aria-label={tNow("Fabric")}
        options={options.map((o) => ({ value: o.id, label: o.name }))}
        value={value}
        onValueChange={onChange}
      />
    </div>
  );
}

export function ColourPicker({
  options,
  value,
  onChange,
}: {
  options: ColourOption[];
  value: string | undefined;
  onChange: (id: string) => void;
}) {
  const current = options.find((o) => o.id === value);
  return (
    <div data-slot="colour" className="flex flex-col gap-2">
      <span className="text-micro font-semibold text-text-2">
        {tNow("Colour")}
        {current ? (
          <span className="font-normal"> · {current.name}</span>
        ) : null}
      </span>
      <div
        role="radiogroup"
        aria-label={tNow("Colour")}
        className="flex flex-wrap gap-3"
      >
        {options.map((o) => {
          const selected = o.id === value;
          return (
            <Pressable
              key={o.id}
              type="button"
              role="radio"
              aria-checked={selected}
              aria-label={o.name}
              title={o.name}
              data-testid={`colour-${o.id}`}
              onClick={() => onChange(o.id)}
              style={{ backgroundColor: o.hex ?? undefined }}
              className={clsx(
                "grid size-9 cursor-pointer place-items-center rounded-pill border text-text transition-[transform,box-shadow] duration-120 ease-standard",
                "hover:scale-110 active:scale-95 focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-accent motion-reduce:transition-none motion-reduce:hover:scale-100",
                selected
                  ? "border-accent ring-2 ring-accent ring-offset-2 ring-offset-bg"
                  : "border-border",
              )}
            >
              {selected ? (
                <Check size={16} aria-hidden className="text-black/60" />
              ) : null}
            </Pressable>
          );
        })}
      </div>
    </div>
  );
}
