"use client";

// DateInput — design.md §8.2b: state default / focus / error / disabled ·
// calendar popover (standalone DatePickerPopover, as built 2026-07-17) ·
// min-date rules (due_at ≥ today+1; target date ≥ today+turnaround
// soft-warn). date-fns for the math (allowed utility reuse).
import { MonthCalendar } from "./MonthCalendar";
import { useState } from "react";
import * as RadixPopover from "@radix-ui/react-popover";
import clsx from "clsx";
import { addDays, format, isBefore, isSameDay, startOfDay } from "date-fns";
import { Calendar } from "@/components/icons";
import { useT } from "@/i18n/I18nProvider";
import { N_ } from "@/i18n/marker";

export interface DateInputProps {
  value: Date | null;
  onChange: (date: Date) => void;
  /** Earliest selectable day (e.g. tomorrow for due_at). */
  minDate?: Date;
  /** Soft-warn threshold (target date < today+turnaround warns, not blocks). */
  softMinDate?: Date;
  softWarning?: string;
  error?: string;
  disabled?: boolean;
  placeholder?: string;
  "aria-label": string;
  className?: string;
}

export function DateInput({
  value,
  onChange,
  minDate,
  softMinDate,
  softWarning = N_("That's earlier than the designer's stated turnaround"),
  error,
  disabled,
  placeholder = N_("Pick a date"),
  className,
  ...rest
}: DateInputProps) {
  const [open, setOpen] = useState(false);
  const showSoftWarning =
    value !== null &&
    softMinDate !== undefined &&
    isBefore(startOfDay(value), startOfDay(softMinDate));

  return (
    <div className={clsx("flex flex-col gap-1", className)}>
      <RadixPopover.Root open={open} onOpenChange={setOpen}>
        <RadixPopover.Trigger
          disabled={disabled}
          aria-invalid={error ? true : undefined}
          className={clsx(
            // Figma form-kit frame (74:801): 14px value, 1.5px error border,
            // 2px accent focus, 40% disabled.
            "flex h-11 items-center justify-between gap-2 rounded-card bg-bg-elev px-3 text-body",
            "transition-colors duration-120 ease-standard motion-reduce:transition-none",
            "disabled:opacity-40",
            error
              ? "border-[1.5px] border-error"
              : "border border-border focus:border-2 focus:border-accent-start",
            value ? "text-text" : "text-text-2",
          )}
          {...rest}
        >
          <span className={value ? "tnum" : undefined}>
            {value ? format(value, "d MMM yyyy") : placeholder}
          </span>
          <Calendar size={18} className="text-text-2" />
        </RadixPopover.Trigger>
        <RadixPopover.Portal>
          <RadixPopover.Content
            sideOffset={4}
            // Collision-clamp canon (2026-07-19): the calendar
            // must never clip off a screen edge (found live as a
            // period-picker clipping right on expendit) — 8px viewport pad.
            collisionPadding={8}
            // z-40 (sheet layer): the calendar opens from inside the quote
            // Sheet (z-40 dialog) — at the z-20 dropdown layer the dialog
            // paints over it and swallows every click, so the due date could
            // never be picked. Same layer as the sheet, later in portal
            // order wins (the same class of fix as Select, W3).
            // p-4: the master (87:1035) pads the panel 16px — the grid never
            // sits flush against the panel edges.
            className="z-40 rounded-card border border-border bg-bg-elev p-4 shadow-lg"
          >
            <DatePickerPopover
              value={value}
              minDate={minDate}
              onSelect={(date) => {
                onChange(date);
                setOpen(false);
              }}
            />
          </RadixPopover.Content>
        </RadixPopover.Portal>
      </RadixPopover.Root>
      {error ? (
        <span className="text-micro text-error">{error}</span>
      ) : showSoftWarning ? (
        <span className="text-micro text-warn-text">{softWarning}</span>
      ) : null}
    </div>
  );
}

/**
 * DatePickerPopover — the month grid in the Figma date-picker master
 * (87:1035), drawn by MonthCalendar.
 */
export function DatePickerPopover({
  value,
  minDate,
  onSelect,
}: {
  value: Date | null;
  minDate?: Date;
  onSelect: (date: Date) => void;
}) {
  const t = useT();
  const min = minDate ? startOfDay(minDate) : undefined;
  return (
    <MonthCalendar
      testId="date-picker"
      density="popover"
      label={t("Choose the day")}
      initialMonth={value ?? new Date()}
      onPick={onSelect}
      isDisabled={(day) => min !== undefined && isBefore(day, min)}
      isSelected={(day) => value !== null && isSameDay(day, value)}
    />
  );
}

/** due_at rule from the contract: earliest tomorrow. */
export function minDueDate(now: Date = new Date()): Date {
  return startOfDay(addDays(now, 1));
}
