"use client";

// FeedTabs — Figma "Feed Tabs" (Following · For You): two text tabs under the
// header, the selected one ink with a short violet bar. Roving tabindex with
// arrow keys; hover, pressed and focus states.
import { Pressable } from "./Pressable";
import { useRef } from "react";
import clsx from "clsx";
import { N_ } from "@/i18n/marker";

export interface FeedTabOption<T extends string> {
  key: T;
  label: string;
}

export function FeedTabs<T extends string>({
  tabs,
  value,
  onChange,
  label = N_("Feed"),
  className,
}: {
  tabs: readonly FeedTabOption<T>[];
  value: T;
  onChange: (key: T) => void;
  label?: string;
  className?: string;
}) {
  const refs = useRef<(HTMLButtonElement | null)[]>([]);
  const move = (from: number, delta: number) => {
    const next = (from + delta + tabs.length) % tabs.length;
    onChange(tabs[next]!.key);
    refs.current[next]?.focus();
  };
  return (
    <div
      role="tablist"
      aria-label={label}
      className={clsx("flex h-11 items-center justify-center gap-5", className)}
    >
      {tabs.map((tab, i) => {
        const selected = tab.key === value;
        return (
          <Pressable
            key={tab.key}
            ref={(el) => {
              refs.current[i] = el;
            }}
            type="button"
            role="tab"
            aria-selected={selected}
            tabIndex={selected ? 0 : -1}
            onClick={() => onChange(tab.key)}
            onKeyDown={(e) => {
              if (e.key === "ArrowRight") {
                e.preventDefault();
                move(i, 1);
              } else if (e.key === "ArrowLeft") {
                e.preventDefault();
                move(i, -1);
              }
            }}
            className={clsx(
              "relative flex h-11 cursor-pointer items-center rounded-card px-1 text-body transition-colors duration-120 ease-standard motion-reduce:transition-none",
              "active:bg-pressed",
              selected
                ? "font-semibold text-text"
                : "text-text-2 hover:text-text",
            )}
          >
            {tab.label}
            {selected ? (
              <span
                aria-hidden
                className="absolute start-1/2 bottom-1 h-0.5 w-5 -translate-x-1/2 rtl:translate-x-1/2 rounded-pill bg-accent"
              />
            ) : null}
          </Pressable>
        );
      })}
    </div>
  );
}
