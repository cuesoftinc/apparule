"use client";

// Fabric (a designed Select) and colour (a swatch row) for Try On; picking
// either retints the garment live.
import { Pressable } from "@/components/ui/Pressable";
import clsx from "clsx";
import { useLayoutEffect, useRef, useState } from "react";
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

const SWATCH_PX = 36;
const SWATCH_GAP_PX = 12;

/** Swatches per row so the rows are even: 9 in a room for 8 sit 5 and 4, never 8 and 1. */
export function swatchColumns(count: number, width: number): number {
  const fit = Math.max(
    1,
    Math.floor((width + SWATCH_GAP_PX) / (SWATCH_PX + SWATCH_GAP_PX)),
  );
  return Math.min(count, Math.ceil(count / Math.ceil(count / fit)));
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
  const row = useRef<HTMLDivElement>(null);
  const [width, setWidth] = useState(0);
  useLayoutEffect(() => {
    const el = row.current;
    if (!el) return;
    setWidth(el.clientWidth);
    const watch = new ResizeObserver(() => setWidth(el.clientWidth));
    watch.observe(el);
    return () => watch.disconnect();
  }, []);
  const columns = width > 0 ? swatchColumns(options.length, width) : 0;
  return (
    <div data-slot="colour" className="flex flex-col gap-2">
      <span className="text-micro font-semibold text-text-2">
        {tNow("Colour")}
        {current ? (
          <span className="font-normal"> · {current.name}</span>
        ) : null}
      </span>
      <div
        ref={row}
        role="radiogroup"
        aria-label={tNow("Colour")}
        data-columns={columns || undefined}
        className={clsx("gap-3", columns ? "grid" : "flex flex-wrap")}
        style={
          columns
            ? { gridTemplateColumns: `repeat(${columns}, ${SWATCH_PX}px)` }
            : undefined
        }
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
