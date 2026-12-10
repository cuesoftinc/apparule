"use client";

// Start Time (Figma): hour, minute and AM or PM lists in a centred dialog.
// A designed picker, no native time control.
import { Pressable } from "@/components/ui/Pressable";
import clsx from "clsx";
import { useEffect, useRef, useState } from "react";
import { Sheet } from "@/components/ui/Sheet";
import { clockFrom, clockParts } from "./calendar-days";
import { useT } from "@/i18n/I18nProvider";

const HOURS = [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12];
const MINUTES = [0, 15, 30, 45];

function Option({
  label,
  selected,
  onClick,
  ariaLabel,
}: {
  label: string;
  selected: boolean;
  onClick: () => void;
  ariaLabel: string;
}) {
  const ref = useRef<HTMLButtonElement>(null);
  // The chosen hour is in view when the dialog opens.
  useEffect(() => {
    if (selected) ref.current?.scrollIntoView({ block: "center" });
  }, [selected]);
  return (
    <Pressable
      ref={ref}
      type="button"
      role="option"
      aria-selected={selected}
      aria-label={ariaLabel}
      onClick={onClick}
      className={clsx(
        "tnum h-10 w-16 shrink-0 cursor-pointer rounded-card text-body transition-colors duration-120 ease-standard motion-reduce:transition-none",
        selected
          ? "bg-accent-tint font-semibold text-text"
          : "text-text-2 hover:bg-hover active:bg-pressed",
      )}
    >
      {label}
    </Pressable>
  );
}

function TimeBody({
  initial,
  onCancel,
  onApply,
}: {
  initial: string;
  onCancel: () => void;
  onApply: (hhmm: string) => void;
}) {
  const t = useT();
  const parts = clockParts(initial);
  const [hour, setHour] = useState(parts.hour12);
  const [minute, setMinute] = useState(
    MINUTES.includes(parts.minute) ? parts.minute : 0,
  );
  const [pm, setPm] = useState(parts.pm);
  const pad = (n: number) => String(n).padStart(2, "0");
  return (
    <div
      data-testid="time-picker"
      className="mx-auto w-[min(100%,300px)] rounded-card border border-border p-3"
    >
      <p className="mb-2 text-center text-body font-semibold text-text">
        {t("Start Time")}
      </p>
      <div className="flex justify-center gap-2">
        <div
          role="listbox"
          aria-label={t("Hour")}
          className="flex h-[200px] flex-col gap-1 overflow-y-auto"
        >
          {HOURS.map((h) => (
            <Option
              key={h}
              label={pad(h)}
              ariaLabel={t("{h} o’clock", { h: h })}
              selected={h === hour}
              onClick={() => setHour(h)}
            />
          ))}
        </div>
        <div
          role="listbox"
          aria-label={t("Minute")}
          className="flex h-[200px] flex-col gap-1"
        >
          {MINUTES.map((m) => (
            <Option
              key={m}
              label={pad(m)}
              ariaLabel={t("{m} minutes", { m: m })}
              selected={m === minute}
              onClick={() => setMinute(m)}
            />
          ))}
        </div>
        <div
          role="listbox"
          aria-label={t("AM or PM")}
          className="flex h-[200px] flex-col gap-1"
        >
          <Option
            label={t("AM")}
            ariaLabel={t("AM")}
            selected={!pm}
            onClick={() => setPm(false)}
          />
          <Option
            label={t("PM")}
            ariaLabel={t("PM")}
            selected={pm}
            onClick={() => setPm(true)}
          />
        </div>
      </div>
      <div className="mt-3 flex items-center justify-end gap-2">
        <Pressable
          type="button"
          onClick={onCancel}
          className="h-10 cursor-pointer rounded-card px-4 text-body font-bold text-accent-text transition-colors duration-120 ease-standard hover:bg-hover active:bg-pressed motion-reduce:transition-none"
        >
          {t("Cancel")}
        </Pressable>
        <Pressable
          type="button"
          onClick={() => onApply(clockFrom(hour, minute, pm))}
          className="h-10 cursor-pointer rounded-card bg-accent px-5 text-body font-bold text-on-accent transition-[color,background-color,border-color,transform] duration-120 ease-standard hover:bg-accent-pressed active:bg-accent-pressed active:scale-[0.98] motion-reduce:active:scale-100 motion-reduce:transition-none"
        >
          {t("Done")}
        </Pressable>
      </div>
    </div>
  );
}

export function AdsTimeDialog({
  open,
  onOpenChange,
  value,
  onApply,
}: {
  open: boolean;
  onOpenChange: (open: boolean) => void;
  value: string;
  onApply: (hhmm: string) => void;
}) {
  const t = useT();
  return (
    <Sheet
      open={open}
      onOpenChange={onOpenChange}
      title={t("Start Time")}
      centered
    >
      {open ? (
        <TimeBody
          initial={value}
          onCancel={() => onOpenChange(false)}
          onApply={(v) => {
            onApply(v);
            onOpenChange(false);
          }}
        />
      ) : null}
    </Sheet>
  );
}
