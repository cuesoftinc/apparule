"use client";

// Select / OptionRow — design.md §8.2b: trigger default / focus / error /
// disabled · OptionRow default / selected (check) · contexts:
// decline-reason enum, dispute reason picker, NG-state, bank (KYC),
// language. Radix select supplies behavior; visuals are token-built.
import * as RadixSelect from "@radix-ui/react-select";
import clsx from "clsx";
import { Check, ChevronDown } from "lucide-react";
import { useSyncExternalStore } from "react";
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
  /** `line` is the underline field of the settings forms. */
  variant?: "box" | "line";
}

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
  variant = "box",
  ...rest
}: SelectProps) {
  const hydrated = useHydrated();
  const triggerClass =
    variant === "line"
      ? clsx(
          "flex h-14 w-full cursor-pointer items-center justify-between gap-2 border-0 border-b bg-transparent px-0 text-body-lg text-text",
          "transition-colors duration-120 ease-standard motion-reduce:transition-none",
          "data-[placeholder]:text-text-2 disabled:cursor-not-allowed disabled:opacity-40",
          error
            ? "border-error"
            : "border-border focus-visible:border-b-2 focus-visible:border-accent-start",
        )
      : clsx(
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
