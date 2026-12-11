"use client";

// Select / OptionRow — design.md §8.2b: trigger default / focus / error /
// disabled · OptionRow default / selected (check) · contexts:
// decline-reason enum, dispute reason picker, NG-state, bank (KYC),
// language. Radix select supplies behavior; visuals are token-built.
import * as RadixPopover from "@radix-ui/react-popover";
import * as RadixSelect from "@radix-ui/react-select";
import clsx from "clsx";
import { Check, ChevronDown } from "@/components/icons";
import { Input } from "./Input";
import { Pressable } from "./Pressable";
import {
  useEffect,
  useId,
  useRef,
  useState,
  useSyncExternalStore,
} from "react";
import { useT } from "@/i18n/I18nProvider";
import { N_ } from "@/i18n/marker";

export interface SelectOption {
  value: string;
  label: string;
}

export interface SelectProps {
  options: SelectOption[];
  value: string | undefined;
  onValueChange: (value: string) => void;
  placeholder?: string;
  error?: string;
  disabled?: boolean;
  /** Accessible name for the trigger. */
  "aria-label": string;
  className?: string;
  /** `compact` is the footer's 32 px trigger in caption type. */
  size?: "default" | "compact";
  /** A search field above the options; on by default from SEARCH_FROM options. */
  searchable?: boolean;
}

/** A list this long (a country, a bank, a state) comes with a search field. */
export const SEARCH_FROM = 12;

const subscribe = () => () => {};

/** False in the server HTML and on the hydrating render, true once the page runs. */
function useHydrated(): boolean {
  return useSyncExternalStore(
    subscribe,
    () => true,
    () => false,
  );
}

export function Select({
  options,
  value,
  onValueChange,
  placeholder = N_("Select…"),
  error,
  disabled,
  className,
  size = "default",
  searchable = options.length >= SEARCH_FROM,
  ...rest
}: SelectProps) {
  const hydrated = useHydrated();
  const triggerClass = clsx(
    // Figma form-kit frame (74:801): 14px value, 1.5px error border,
    // 2px accent focus, 40% disabled.
    "flex items-center justify-between gap-2 rounded-card bg-bg-elev text-text",
    size === "compact" ? "h-8 px-2 text-caption" : "h-11 px-3 text-body",
    "cursor-pointer disabled:cursor-not-allowed",
    "transition-colors duration-120 ease-standard motion-reduce:transition-none",
    "data-[placeholder]:text-text-2 disabled:opacity-40",
    error
      ? "border-[1.5px] border-error"
      : "border border-border focus:border-2 focus:border-accent-start",
  );
  const iconSize = size === "compact" ? 14 : 18;
  const selected = options.find((option) => option.value === value);

  // Radix writes a hidden native <select> form shim into the server HTML (it
  // cannot know yet whether the trigger sits in a form) and drops it once the
  // page runs. Until then the trigger is drawn from plain parts, so no native
  // control is in the page at any time, with scripts off or before hydration.
  if (!hydrated) {
    return (
      <div className={clsx("flex flex-col gap-1", className)}>
        <button
          type="button"
          aria-expanded={false}
          aria-haspopup="listbox"
          data-state="closed"
          data-placeholder={selected ? undefined : ""}
          disabled={disabled}
          className={triggerClass}
          {...rest}
        >
          <span style={{ pointerEvents: "none" }}>
            {selected ? selected.label : placeholder}
          </span>
          <span aria-hidden="true" style={{ pointerEvents: "none" }}>
            <ChevronDown size={iconSize} className="text-text-2" />
          </span>
        </button>
        {error ? (
          <span className="text-caption text-error">{error}</span>
        ) : null}
      </div>
    );
  }

  if (searchable) {
    return (
      <div className={clsx("flex flex-col gap-1", className)}>
        <SearchableList
          options={options}
          value={value}
          onValueChange={onValueChange}
          placeholder={placeholder}
          disabled={disabled}
          error={error}
          triggerClass={triggerClass}
          iconSize={iconSize}
          label={rest["aria-label"]}
        />
        {error ? (
          <span className="text-caption text-error">{error}</span>
        ) : null}
      </div>
    );
  }

  return (
    <div className={clsx("flex flex-col gap-1", className)}>
      {/* value ?? "" keeps Radix controlled from first render — passing
          undefined then a string flips uncontrolled→controlled (React
          warning); the empty string still renders the placeholder. */}
      <RadixSelect.Root
        value={value ?? ""}
        onValueChange={onValueChange}
        disabled={disabled}
      >
        <RadixSelect.Trigger
          aria-invalid={error ? true : undefined}
          className={triggerClass}
          {...rest}
        >
          <RadixSelect.Value placeholder={placeholder} />
          <RadixSelect.Icon>
            <ChevronDown size={iconSize} className="text-text-2" />
          </RadixSelect.Icon>
        </RadixSelect.Trigger>
        <RadixSelect.Portal>
          <RadixSelect.Content
            position="popper"
            sideOffset={4}
            // Collision-clamp canon (2026-07-19): dropdowns
            // stay fully inside the viewport — 8px pad off every edge.
            collisionPadding={8}
            // z-40 (sheet layer): a Select opened from inside a Sheet must
            // paint above the z-30 dialog overlay — same layer as the sheet,
            // later in portal order (W3 fix; was z-20 dropdown).
            className="z-40 max-h-72 min-w-[var(--radix-select-trigger-width)] overflow-y-auto rounded-card border border-border bg-bg-elev py-1 shadow-lg"
          >
            <RadixSelect.Viewport>
              {options.map((option) => (
                <OptionRow key={option.value} option={option} />
              ))}
            </RadixSelect.Viewport>
          </RadixSelect.Content>
        </RadixSelect.Portal>
      </RadixSelect.Root>
      {error ? <span className="text-caption text-error">{error}</span> : null}
    </div>
  );
}

/** OptionRow — default / selected (check trailing). */
export function OptionRow({ option }: { option: SelectOption }) {
  return (
    <RadixSelect.Item
      value={option.value}
      className={clsx(
        "flex cursor-pointer items-center justify-between gap-3 px-3 py-2.5 text-body text-text outline-none",
        "data-[highlighted]:bg-border/30 data-[state=checked]:font-semibold",
      )}
    >
      <RadixSelect.ItemText>{option.label}</RadixSelect.ItemText>
      <RadixSelect.ItemIndicator>
        <Check size={16} className="text-text" />
      </RadixSelect.ItemIndicator>
    </RadixSelect.Item>
  );
}

const fold = (text: string) =>
  text.normalize("NFD").replace(/\p{M}/gu, "").toLowerCase();

/**
 * A long list in a popover: a search field on top, then the options. Arrow
 * keys move between the field and the options, Enter or Space on an option
 * selects it, Enter in the field selects the first match, Escape closes.
 */
function SearchableList({
  options,
  value,
  onValueChange,
  placeholder,
  disabled,
  error,
  triggerClass,
  iconSize,
  label,
}: {
  options: SelectOption[];
  value: string | undefined;
  onValueChange: (value: string) => void;
  placeholder: string;
  disabled?: boolean;
  error?: string;
  triggerClass: string;
  iconSize: number;
  label: string;
}) {
  const t = useT();
  const listId = useId();
  const [open, setOpen] = useState(false);
  const [query, setQuery] = useState("");
  const field = useRef<HTMLInputElement>(null);
  const list = useRef<HTMLDivElement>(null);
  const needle = fold(query.trim());
  const shown = needle
    ? options.filter((option) => fold(option.label).includes(needle))
    : options;
  const selected = options.find((option) => option.value === value);
  const rows = () =>
    Array.from(
      list.current?.querySelectorAll<HTMLElement>('[role="option"]') ?? [],
    );

  useEffect(() => {
    if (!open) return;
    list.current
      ?.querySelector('[aria-selected="true"]')
      ?.scrollIntoView?.({ block: "center" });
  }, [open]);

  const pick = (next: string) => {
    onValueChange(next);
    setOpen(false);
    setQuery("");
  };
  const step = (from: number, by: number) => {
    const all = rows();
    const to = from + by;
    if (to < 0) field.current?.focus();
    else all[Math.min(to, all.length - 1)]?.focus();
  };

  return (
    <RadixPopover.Root
      open={open}
      onOpenChange={(next) => {
        setOpen(next);
        if (!next) setQuery("");
      }}
    >
      <RadixPopover.Trigger asChild>
        <button
          type="button"
          role="combobox"
          aria-label={label}
          aria-expanded={open}
          aria-controls={listId}
          aria-haspopup="listbox"
          aria-invalid={error ? true : undefined}
          data-placeholder={selected ? undefined : ""}
          disabled={disabled}
          className={triggerClass}
        >
          <span className="truncate">
            {selected ? selected.label : placeholder}
          </span>
          <ChevronDown
            size={iconSize}
            aria-hidden
            className="shrink-0 text-text-2"
          />
        </button>
      </RadixPopover.Trigger>
      <RadixPopover.Portal>
        <RadixPopover.Content
          align="start"
          sideOffset={4}
          collisionPadding={8}
          // z-40: the sheet layer, so a list opened inside a Sheet paints above it.
          className="z-40 min-w-[max(var(--radix-popover-trigger-width),14rem)] overflow-hidden rounded-card border border-border bg-bg-elev shadow-lg"
        >
          <div className="border-b border-border p-2">
            <Input
              ref={field}
              kind="search"
              aria-label={t("Search")}
              placeholder={t("Search")}
              autoComplete="off"
              value={query}
              onChange={(event) => setQuery(event.target.value)}
              onKeyDown={(event) => {
                if (event.key === "ArrowDown") {
                  event.preventDefault();
                  rows()[0]?.focus();
                } else if (event.key === "Enter" && shown[0]) {
                  event.preventDefault();
                  pick(shown[0].value);
                }
              }}
            />
          </div>
          <div
            ref={list}
            id={listId}
            role="listbox"
            aria-label={label}
            className="max-h-64 overflow-y-auto py-1"
            onKeyDown={(event) => {
              const at = rows().indexOf(document.activeElement as HTMLElement);
              if (at < 0) return;
              if (event.key === "ArrowDown") step(at, 1);
              else if (event.key === "ArrowUp") step(at, -1);
              else if (event.key === "Home") rows()[0]?.focus();
              else if (event.key === "End") rows().at(-1)?.focus();
              else return;
              event.preventDefault();
            }}
          >
            {shown.length === 0 ? (
              <p role="status" className="px-3 py-3 text-caption text-text-2">
                {t("No results found")}
              </p>
            ) : (
              shown.map((option) => {
                const checked = option.value === value;
                return (
                  <Pressable
                    key={option.value}
                    role="option"
                    aria-selected={checked}
                    tabIndex={-1}
                    onClick={() => pick(option.value)}
                    onKeyDown={(event) => {
                      if (event.key === "Enter" || event.key === " ") {
                        event.preventDefault();
                        pick(option.value);
                      }
                    }}
                    className={clsx(
                      "flex w-full items-center justify-between gap-3 px-3 py-2.5 text-start text-body text-text outline-none",
                      "hover:bg-border/30 focus-visible:bg-border/30",
                      checked && "font-semibold",
                    )}
                  >
                    <span className="truncate">{option.label}</span>
                    {checked ? (
                      <Check
                        size={16}
                        aria-hidden
                        className="shrink-0 text-text"
                      />
                    ) : null}
                  </Pressable>
                );
              })
            )}
          </div>
        </RadixPopover.Content>
      </RadixPopover.Portal>
    </RadixPopover.Root>
  );
}
