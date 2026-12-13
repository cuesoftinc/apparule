"use client";

// TabList — the one tab strip: role=tablist, roving tabindex, arrow / Home /
// End keys, a pointer, hover, pressed and focus state on every tab, and the
// selected tab's indicator. `layout` fill spreads the tabs across the row
// under a hairline (the Tabs and Profile Tabs); inline packs them at the
// centre or start. `indicator` underline is the full-width ink line, bar the
// short accent bar. `onMedia` is the strip over a photograph (the Reels
// header). Tabs, FeedTabs-style strips and every other tablist are this.
import { useRef, type KeyboardEvent, type ReactNode } from "react";
import clsx from "clsx";
import { Pressable } from "./Pressable";

export interface TabItem<T extends string> {
  key: T;
  label: ReactNode;
  /** The tab's name when its label is a glyph. */
  ariaLabel?: string;
  id?: string;
  /** The id of the panel this tab controls. */
  controls?: string;
  /** Written as data-tab. */
  testId?: string;
}

export interface TabListProps<T extends string> {
  tabs: readonly TabItem<T>[];
  value: T;
  onChange: (key: T) => void;
  label: string;
  layout?: "fill" | "inline";
  indicator?: "underline" | "bar";
  /** md is a 44 hit target, lg 48. */
  size?: "md" | "lg";
  onMedia?: boolean;
  className?: string;
  /** Written as data-testid on the tablist. */
  testId?: string;
}

export function TabList<T extends string>({
  tabs,
  value,
  onChange,
  label,
  layout = "inline",
  indicator = "bar",
  size = "md",
  onMedia = false,
  className,
  testId,
}: TabListProps<T>) {
  const refs = useRef<(HTMLButtonElement | null)[]>([]);
  const fill = layout === "fill";

  function onKeyDown(event: KeyboardEvent<HTMLButtonElement>, index: number) {
    const last = tabs.length - 1;
    const next =
      event.key === "ArrowRight"
        ? (index + 1) % tabs.length
        : event.key === "ArrowLeft"
          ? (index + last) % tabs.length
          : event.key === "Home"
            ? 0
            : event.key === "End"
              ? last
              : null;
    if (next === null) return;
    event.preventDefault();
    onChange(tabs[next]!.key);
    refs.current[next]?.focus();
  }

  return (
    <div
      role="tablist"
      aria-label={label}
      data-testid={testId}
      className={clsx(
        "flex",
        fill ? "border-b border-border" : "items-center justify-center",
        className,
      )}
    >
      {tabs.map((tab, index) => {
        const selected = tab.key === value;
        return (
          <Pressable
            key={tab.key}
            ref={(el) => {
              refs.current[index] = el;
            }}
            type="button"
            role="tab"
            id={tab.id}
            aria-selected={selected}
            aria-label={tab.ariaLabel}
            aria-controls={tab.controls}
            data-tab={tab.testId}
            tabIndex={selected ? 0 : -1}
            onClick={() => onChange(tab.key)}
            onKeyDown={(event) => onKeyDown(event, index)}
            className={clsx(
              "relative flex items-center justify-center gap-2 text-body",
              "transition-colors duration-120 ease-standard motion-reduce:transition-none",
              "focus-visible:outline-2 focus-visible:-outline-offset-2 focus-visible:outline-accent",
              size === "lg" ? "h-12" : "h-11",
              fill ? "flex-1 rounded-sm" : "rounded-card px-2.5",
              onMedia ? "active:opacity-80" : "active:bg-pressed",
              fill ? "hover:bg-hover" : null,
              selected
                ? "font-semibold"
                : fill
                  ? "font-semibold"
                  : "font-medium",
              onMedia
                ? selected
                  ? "text-on-media"
                  : "text-on-media-soft hover:text-on-media"
                : selected
                  ? "text-text"
                  : "text-text-2 hover:text-text",
            )}
          >
            {tab.label}
            {selected ? (
              <span
                aria-hidden
                data-testid="tab-indicator"
                className={clsx(
                  "absolute",
                  indicator === "underline"
                    ? "inset-x-0 bottom-0 h-0.5 bg-text"
                    : "bottom-1 start-1/2 h-0.5 w-6 -translate-x-1/2 rounded-pill bg-accent rtl:translate-x-1/2",
                )}
              />
            ) : null}
          </Pressable>
        );
      })}
    </div>
  );
}
