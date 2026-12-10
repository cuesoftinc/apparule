"use client";

// Select Dates (Figma): a designed month calendar in a centred dialog that
// picks the first and the last day of the run. No native date control.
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
import { ChevronLeft, ChevronRight } from "lucide-react";
import { useState } from "react";
import { Sheet } from "@/components/ui/Sheet";
import { addDaysYmd, parseYmd, ymd } from "./calendar-days";
import { useT } from "@/i18n/I18nProvider";

const WEEKDAYS = ["S", "M", "T", "W", "T", "F", "S"];
export const MAX_RUN_DAYS = 30;

function RangeCalendar({
  start,
  end,
  today,
  onPick,
  onCancel,
  onDone,
}: {
  start: string;
  end: string | null;
  today: string;
  onPick: (day: string) => void;
  onCancel: () => void;
  onDone: () => void;
}) {
  const t = useT();
  const [month, setMonth] = useState(() => startOfMonth(parseYmd(start)));
  const days = eachDayOfInterval({
    start: startOfWeek(startOfMonth(month)),
    end: endOfWeek(endOfMonth(month)),
  });
  const lastAllowed = end === null ? addDaysYmd(start, MAX_RUN_DAYS) : null;

  return (
    <div
      data-testid="date-range-calendar"
      className="mx-auto w-[min(100%,300px)] rounded-card border border-border p-3"
    >
      <div className="mb-3 flex items-center justify-between">
        <Pressable
          type="button"
          aria-label={t("Previous month")}
          onClick={() => setMonth((m) => addMonths(m, -1))}
          className="grid size-9 cursor-pointer place-items-center rounded-pill bg-raised text-text transition-colors duration-120 ease-standard hover:bg-hover active:bg-pressed motion-reduce:transition-none"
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
          className="grid size-9 cursor-pointer place-items-center rounded-pill bg-raised text-text transition-colors duration-120 ease-standard hover:bg-hover active:bg-pressed motion-reduce:transition-none"
        >
          <ChevronRight size={18} aria-hidden />
        </Pressable>
      </div>
      <div
        role="grid"
        aria-label={t("Choose the run dates")}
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
          const outside = day.getMonth() !== month.getMonth();
          const isStart = id === start;
          const isEnd = end !== null && id === end;
          const inside = end !== null && id > start && id < end;
          const disabled =
            id < today ||
            (lastAllowed !== null && id > lastAllowed && id !== start);
          return (
            <span
              key={id}
              role="gridcell"
              className={clsx(
                "grid h-10 place-items-center",
                inside && "bg-accent-tint",
                isStart && end !== null && "rounded-s-pill bg-accent-tint",
                isEnd && "rounded-e-pill bg-accent-tint",
              )}
            >
              <Pressable
                type="button"
                disabled={disabled}
                aria-label={format(day, "d MMMM yyyy")}
                aria-pressed={isStart || isEnd}
                onClick={() => onPick(id)}
                className={clsx(
                  "tnum grid size-9 cursor-pointer place-items-center rounded-pill text-body",
                  "transition-colors duration-120 ease-standard motion-reduce:transition-none",
                  isStart || isEnd
                    ? "bg-accent font-semibold text-on-accent"
                    : clsx(
                        outside ? "text-text-2" : "text-text",
                        "hover:bg-hover active:bg-pressed",
                      ),
                  id === today && !(isStart || isEnd) && "border border-accent",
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
          className="h-10 cursor-pointer rounded-card px-4 text-body font-bold text-accent-text transition-colors duration-120 ease-standard hover:bg-hover active:bg-pressed motion-reduce:transition-none"
        >
          {t("Cancel")}
        </Pressable>
        <Pressable
          type="button"
          onClick={onDone}
          disabled={end === null}
          className="h-10 cursor-pointer rounded-card bg-accent px-5 text-body font-bold text-on-accent transition-[color,background-color,border-color,transform] duration-120 ease-standard hover:bg-accent-pressed active:bg-accent-pressed active:scale-[0.98] motion-reduce:active:scale-100 disabled:cursor-not-allowed disabled:opacity-40 motion-reduce:transition-none"
        >
          {t("Done")}
        </Pressable>
      </div>
    </div>
  );
}

export function AdsDateDialog({
  open,
  onOpenChange,
  start,
  end,
  today,
  onApply,
}: {
  open: boolean;
  onOpenChange: (open: boolean) => void;
  start: string;
  end: string;
  /** The first day that can be picked, "YYYY-MM-DD". */
  today: string;
  onApply: (start: string, end: string) => void;
}) {
  const t = useT();
  return (
    <Sheet
      open={open}
      onOpenChange={onOpenChange}
      title={t("Select Dates")}
      centered
    >
      {/* Remount on open so the picks start from the draft's dates. */}
      {open ? (
        <DateRangeBody
          initialStart={start}
          initialEnd={end}
          today={today}
          onCancel={() => onOpenChange(false)}
          onApply={(s, e) => {
            onApply(s, e);
            onOpenChange(false);
          }}
        />
      ) : null}
    </Sheet>
  );
}

function DateRangeBody({
  initialStart,
  initialEnd,
  today,
  onCancel,
  onApply,
}: {
  initialStart: string;
  initialEnd: string;
  today: string;
  onCancel: () => void;
  onApply: (start: string, end: string) => void;
}) {
  const [start, setStart] = useState(initialStart);
  const [end, setEnd] = useState<string | null>(initialEnd);

  const pick = (day: string) => {
    if (end !== null || day < start) {
      setStart(day);
      setEnd(null);
      return;
    }
    if (day === start) return;
    setEnd(day);
  };

  return (
    <RangeCalendar
      start={start}
      end={end}
      today={today}
      onPick={pick}
      onCancel={onCancel}
      onDone={() => end !== null && onApply(start, end)}
    />
  );
}
