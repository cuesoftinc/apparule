"use client";

// SearchSelect: a Select whose list is long enough to need a search field
// (countries). The closed field is the Select's; the open list is a popover
// with a search field over a listbox. Arrow keys move the highlight, Enter
// picks it, Escape closes and returns to the field.
import * as RadixPopover from "@radix-ui/react-popover";
import clsx from "clsx";
import { useEffect, useId, useMemo, useRef, useState } from "react";
import { Check, ChevronDown } from "@/components/icons";
import { filterOptions } from "@/lib/search-options";
import { useT } from "@/i18n/I18nProvider";
import { Input } from "./Input";
import { selectTriggerClass } from "./select-style";
import type { SelectProps } from "./Select";

const MIN_ROOM_BELOW = 200;

export function SearchSelect({
  options,
  value,
  onValueChange,
  placeholder,
  error,
  disabled,
  className,
  size = "default",
  searchLabel,
  "aria-label": ariaLabel,
}: Omit<SelectProps, "searchable">) {
  const t = useT();
  const [open, setOpen] = useState(false);
  const [query, setQuery] = useState("");
  const [active, setActive] = useState(0);
  const listId = useId();
  const listRef = useRef<HTMLUListElement>(null);
  const triggerRef = useRef<HTMLButtonElement>(null);
  // The list stays under its field while the room below holds a usable list: it never flips up over the field above.
  const [below, setBelow] = useState(false);
  const shown = useMemo(() => filterOptions(options, query), [options, query]);
  const selected = options.find((option) => option.value === value);
  const optionId = (i: number) => `${listId}-${i}`;

  const change = (next: boolean) => {
    setOpen(next);
    if (next) {
      const field = triggerRef.current;
      // A field near the screen's foot rises to the middle of its scroller first, so the list can open under it.
      if (
        field &&
        window.innerHeight - field.getBoundingClientRect().bottom <
          MIN_ROOM_BELOW
      ) {
        field.scrollIntoView({ block: "center" });
      }
      const box = field?.getBoundingClientRect();
      setBelow(box ? window.innerHeight - box.bottom >= MIN_ROOM_BELOW : false);
      setQuery("");
      const at = options.findIndex((option) => option.value === value);
      // Nothing is highlighted until a value is already chosen or the person moves: Enter never picks an option they did not reach.
      setActive(at);
    }
  };

  const pick = (optionValue: string) => {
    onValueChange(optionValue);
    setOpen(false);
  };

  useEffect(() => {
    if (!open) return;
    if (active < 0) return;
    listRef.current
      ?.querySelector(`[id="${optionId(active)}"]`)
      ?.scrollIntoView({ block: "nearest" });
    // optionId only reads listId
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [open, active]);

  const onKeyDown = (event: React.KeyboardEvent<HTMLInputElement>) => {
    if (event.nativeEvent.isComposing) return;
    const last = shown.length - 1;
    if (event.key === "ArrowDown") {
      event.preventDefault();
      setActive((i) => Math.min(i + 1, last));
    } else if (event.key === "ArrowUp") {
      event.preventDefault();
      setActive((i) => Math.max(i - 1, 0));
    } else if (event.key === "Home") {
      event.preventDefault();
      setActive(0);
    } else if (event.key === "End") {
      event.preventDefault();
      setActive(Math.max(last, 0));
    } else if (event.key === "Enter" || (event.key === " " && query === "")) {
      // A space only picks while nothing is typed; after that it is part of the name.
      event.preventDefault();
      const option = active >= 0 ? shown[active] : undefined;
      if (option) pick(option.value);
    }
  };

  return (
    <div className={clsx("flex flex-col gap-1", className)}>
      <RadixPopover.Root open={open} onOpenChange={change}>
        <RadixPopover.Trigger asChild>
          <button
            ref={triggerRef}
            type="button"
            role="combobox"
            aria-label={ariaLabel}
            aria-controls={open ? listId : undefined}
            aria-haspopup="listbox"
            aria-expanded={open}
            aria-invalid={error ? true : undefined}
            data-placeholder={selected ? undefined : ""}
            disabled={disabled}
            className={selectTriggerClass(size, !!error)}
          >
            <span className="min-w-0 truncate">
              {selected ? selected.label : placeholder}
            </span>
            <ChevronDown
              size={size === "compact" ? 14 : 18}
              className="shrink-0 text-text-2"
              aria-hidden
            />
          </button>
        </RadixPopover.Trigger>
        <RadixPopover.Portal>
          <RadixPopover.Content
            align="start"
            sideOffset={4}
            collisionPadding={8}
            avoidCollisions={!below}
            onOpenAutoFocus={(event) => {
              event.preventDefault();
              (event.currentTarget as HTMLElement)
                .querySelector<HTMLInputElement>("input")
                ?.focus();
            }}
            // z-40 (sheet layer): opened from inside a Sheet it paints above it.
            className="z-40 flex max-h-[min(22rem,var(--radix-popover-content-available-height))] w-[var(--radix-popover-trigger-width)] flex-col overflow-hidden rounded-card border border-border bg-bg-elev shadow-lg"
          >
            <div className="shrink-0 border-b border-border p-2">
              <Input
                kind="search"
                aria-label={searchLabel ?? t("Search")}
                aria-controls={listId}
                aria-activedescendant={
                  active >= 0 && active < shown.length
                    ? optionId(active)
                    : undefined
                }
                aria-autocomplete="list"
                autoComplete="off"
                autoCorrect="off"
                spellCheck={false}
                placeholder={searchLabel ?? t("Search")}
                value={query}
                onChange={(event) => {
                  setQuery(event.target.value);
                  setActive(0);
                }}
                onKeyDown={onKeyDown}
              />
            </div>
            <ul
              ref={listRef}
              id={listId}
              role="listbox"
              aria-label={ariaLabel}
              className="min-h-0 flex-1 overflow-y-auto py-1"
            >
              {shown.map((option, i) => (
                <li
                  key={option.value}
                  id={optionId(i)}
                  role="option"
                  aria-selected={option.value === value}
                  data-active={i === active || undefined}
                  onClick={() => pick(option.value)}
                  onMouseMove={() => i !== active && setActive(i)}
                  className={clsx(
                    "flex cursor-pointer items-center justify-between gap-3 px-3 py-2.5 text-body text-text",
                    "data-[active]:bg-border/30 active:bg-pressed",
                    option.value === value && "font-semibold",
                  )}
                >
                  <span className="min-w-0 truncate">{option.label}</span>
                  {option.value === value ? (
                    <Check
                      size={16}
                      className="shrink-0 text-text"
                      aria-hidden
                    />
                  ) : null}
                </li>
              ))}
            </ul>
            {shown.length === 0 ? (
              <p role="status" className="px-3 py-4 text-body text-text-2">
                {t("No results found")}
              </p>
            ) : null}
          </RadixPopover.Content>
        </RadixPopover.Portal>
      </RadixPopover.Root>
      {error ? <span className="text-caption text-error">{error}</span> : null}
    </div>
  );
}
