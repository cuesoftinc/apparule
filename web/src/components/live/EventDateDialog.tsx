"use client";

// Select Date (Figma): a designed month calendar in a centred dialog that
// picks the day of an event. No native date control.
import { Button } from "@/components/ui/Button";
import { Pressable } from "@/components/ui/Pressable";
import clsx from "clsx";
import {
  addMonths,
  eachDayOfInterval,
  endOfMonth,
  endOfWeek,
  format,
  startOfMonth,
  startOfWeek,
} from "date-fns";
import { ChevronLeft, ChevronRight } from "@/components/icons";
import { useState } from "react";
import { parseYmd, ymd } from "@/components/ads/calendar-days";
import { Sheet } from "@/components/ui/Sheet";
import { useT } from "@/i18n/I18nProvider";

const WEEKDAYS = ["S", "M", "T", "W", "T", "F", "S"];

const NAV =
  "grid size-9 cursor-pointer place-items-center rounded-pill bg-raised text-text transition-colors duration-120 ease-standard hover:bg-hover active:bg-pressed motion-reduce:transition-none";

function DayPicker({
  initial,
  today,
  onCancel,
  onApply,
}: {
  initial: string;
  today: string;
  onCancel: () => void;
  onApply: (day: string) => void;
}) {
  const t = useT();
  const [picked, setPicked] = useState(initial);
  const [month, setMonth] = useState(() => startOfMonth(parseYmd(initial)));
  const days = eachDayOfInterval({
    start: startOfWeek(startOfMonth(month)),
    end: endOfWeek(endOfMonth(month)),
  });
  return (
    <div
      data-testid="event-date-calendar"
      className="mx-auto w-[min(100%,300px)] rounded-card border border-border p-3"
    >
      <div className="mb-3 flex items-center justify-between">
        <Pressable
          type="button"
          aria-label={t("Previous month")}
          onClick={() => setMonth((m) => addMonths(m, -1))}
          className={NAV}
        >
          <ChevronLeft size={18} aria-hidden />
        </Pressable>
        <span className="text-body font-semibold text-text">
          {format(month, "MMMM yyyy")}
        </span>
        <Pressable
          type="button"
          aria-label={t("Next month")}
          onClick={() => setMonth((m) => addMonths(m, 1))}
          className={NAV}
        >
          <ChevronRight size={18} aria-hidden />
        </Pressable>
      </div>
      <div
        role="grid"
        aria-label={t("Choose the day")}
        className="grid grid-cols-7"
      >
        {WEEKDAYS.map((d, i) => (
          <span
            key={i}
            role="columnheader"
            className="grid h-8 place-items-center text-micro font-semibold text-text-2"
          >
            {d}
          </span>
        ))}
        {days.map((day) => {
          const id = ymd(day);
          const selected = id === picked;
          return (
            <span
              key={id}
              role="gridcell"
              className="grid h-10 place-items-center"
            >
              <Pressable
                type="button"
                disabled={id < today}
                aria-label={format(day, "d MMMM yyyy")}
                aria-pressed={selected}
                onClick={() => setPicked(id)}
                className={clsx(
                  "tnum grid size-9 cursor-pointer place-items-center rounded-pill text-body",
                  "transition-colors duration-120 ease-standard motion-reduce:transition-none",
                  selected
                    ? "bg-accent font-semibold text-on-accent"
                    : clsx(
                        day.getMonth() !== month.getMonth()
                          ? "text-text-2"
                          : "text-text",
                        "hover:bg-hover active:bg-pressed",
                      ),
                  id === today && !selected && "border border-accent",
                  "disabled:cursor-not-allowed disabled:text-text-2 disabled:opacity-40 disabled:hover:bg-transparent",
                )}
              >
                {day.getDate()}
              </Pressable>
            </span>
          );
        })}
      </div>
      <div className="mt-3 flex items-center justify-end gap-2">
        <Pressable
          type="button"
          onClick={onCancel}
          className="h-10 cursor-pointer rounded-card px-page text-body font-bold text-accent-text transition-colors duration-120 ease-standard hover:bg-hover active:bg-pressed motion-reduce:transition-none"
        >
          {t("Cancel")}
        </Pressable>
        <Button
          kind="primary"
          size="md"
          type="button"
          onClick={() => onApply(picked)}
          className=""
        >
          {t("Done")}
        </Button>
      </div>
    </div>
  );
}

export function EventDateDialog({
  open,
  onOpenChange,
  value,
  today,
  onApply,
}: {
  open: boolean;
  onOpenChange: (open: boolean) => void;
  /** "YYYY-MM-DD" */
  value: string;
  /** The first day that can be picked. */
  today: string;
  onApply: (day: string) => void;
}) {
  const t = useT();
  return (
    <Sheet
      open={open}
      onOpenChange={onOpenChange}
      title={t("Select Date")}
      centered
    >
      {open ? (
        <DayPicker
          initial={value}
          today={today}
          onCancel={() => onOpenChange(false)}
          onApply={(day) => {
            onApply(day);
            onOpenChange(false);
          }}
        />
      ) : null}
    </Sheet>
  );
}
