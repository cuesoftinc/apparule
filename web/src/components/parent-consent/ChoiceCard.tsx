"use client";

// A one-of-several choice drawn as a card (the age step's bands), and a tick
// box drawn the same way: the mobile Choice Row on the web, never a native
// radio or checkbox.
import { Pressable } from "@/components/ui/Pressable";
import clsx from "clsx";
import { Check } from "@/components/icons";
import type { ReactNode } from "react";

const frame = clsx(
  "flex w-full cursor-pointer gap-3 rounded-card border px-4 py-3.5 text-start",
  "transition-colors duration-120 ease-standard motion-reduce:transition-none",
  "focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-accent",
);

export function ChoiceCard({
  title,
  detail,
  leading,
  selected,
  onSelect,
}: {
  title: string;
  detail?: string;
  /** A picture between the ring and the text, such as a body silhouette. */
  leading?: ReactNode;
  selected: boolean;
  onSelect: () => void;
}) {
  return (
    <Pressable
      type="button"
      role="radio"
      aria-checked={selected}
      onClick={onSelect}
      className={clsx(
        frame,
        leading ? "items-center" : "items-start",
        selected
          ? "border-accent bg-accent-tint"
          : "border-border bg-bg-elev hover:bg-hover active:bg-pressed",
      )}
    >
      <span
        aria-hidden
        className={clsx(
          "grid size-5 shrink-0 place-items-center rounded-pill border-[1.5px]",
          !leading && "mt-0.5",
          selected ? "border-accent" : "border-text-2",
        )}
      >
        {selected ? <span className="size-2.5 rounded-pill bg-accent" /> : null}
      </span>
      {leading}
      <span className="flex min-w-0 flex-col gap-0.5">
        <span className="text-body font-semibold text-text">{title}</span>
        {detail ? (
          <span className="text-caption text-text-2">{detail}</span>
        ) : null}
      </span>
    </Pressable>
  );
}

export function TickRow({
  label,
  checked,
  onChange,
}: {
  label: string;
  checked: boolean;
  onChange: (checked: boolean) => void;
}) {
  return (
    <Pressable
      type="button"
      role="checkbox"
      aria-checked={checked}
      onClick={() => onChange(!checked)}
      className={clsx(
        frame,
        "items-center border-transparent px-1 hover:bg-hover active:bg-pressed",
      )}
    >
      <span
        aria-hidden
        className={clsx(
          "grid size-5 shrink-0 place-items-center rounded-md border-[1.5px]",
          checked ? "border-accent bg-accent text-on-accent" : "border-text-2",
        )}
      >
        {checked ? <Check size={14} /> : null}
      </span>
      <span className="text-body text-text">{label}</span>
    </Pressable>
  );
}
