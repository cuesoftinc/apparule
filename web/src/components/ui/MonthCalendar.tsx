"use client";

// MonthCalendar — the one month grid: previous / next month, a Sunday-first
// S M T W T F S header and a day cell per date, drawn once for the date popover
// (DateInput), the event day dialog and the ads date-range dialog. Callers
// decide which days are disabled, selected or inside a range; the grid draws
// them. `density` popover is the Figma date-picker master (87:1035: 252 px
// grid, outside-month cells blank, gradient selected pill); dialog is the
// card calendar of the centred date dialogs (300 px, outside days dimmed).
import { useState } from "react";
import clsx from "clsx";
import {
  addMonths,
  eachDayOfInterval,
  endOfMonth,
  endOfWeek,
  format,
  isSameMonth,
  isToday,
  startOfMonth,
  startOfWeek,
} from "date-fns";
import { ChevronLeft, ChevronRight } from "@/components/icons";
import { useT } from "@/i18n/I18nProvider";
import { IconButton } from "./IconButton";
import { Pressable } from "./Pressable";

export type RangeMark = "start" | "end" | "inside" | "only";

export interface MonthCalendarProps {
  /** The month shown first. */
  initialMonth: Date;
  /** Names the grid for assistive tech ("Choose the day"). */
  label: string;
  density?: "popover" | "dialog";
  onPick: (day: Date) => void;
  isDisabled?: (day: Date) => boolean;
  isSelected?: (day: Date) => boolean;
  /** A day's place in a picked range; draws the tint band behind the run. */
  rangeMark?: (day: Date) => RangeMark | null;
  testId?: string;
}

const WEEKDAYS = ["S", "M", "T", "W", "T", "F", "S"];

export function MonthCalendar({
  initialMonth,
  label,
  density = "dialog",
  onPick,
  isDisabled,
  isSelected,
  rangeMark,
  testId,
}: MonthCalendarProps) {
  const t = useT();
  const [month, setMonth] = useState(() => startOfMonth(initialMonth));
  const popover = density === "popover";
  const days = eachDayOfInterval({
    start: startOfWeek(startOfMonth(month), { weekStartsOn: 0 }),
    end: endOfWeek(endOfMonth(month), { weekStartsOn: 0 }),
  });
  return (
    <div
      data-testid={testId}
      className={clsx(
        "select-none",
        popover
          ? "w-[252px]"
          : "mx-auto w-[min(100%,300px)] rounded-card border border-border p-3",
      )}
    >
      <div
        className={clsx(
          "flex items-center justify-between",
          popover ? "mb-2" : "mb-3",
        )}
      >
        <IconButton
          size="sm"
          tone={popover ? "muted" : "raised"}
          aria-label={t("Previous month")}
          onClick={() => setMonth((m) => addMonths(m, -1))}
        >
          <ChevronLeft size={18} aria-hidden />
        </IconButton>
        <span className="text-body font-semibold text-text">
          {format(month, "MMMM yyyy")}
        </span>
        <IconButton
          size="sm"
          tone={popover ? "muted" : "raised"}
          aria-label={t("Next month")}
          onClick={() => setMonth((m) => addMonths(m, 1))}
        >
          <ChevronRight size={18} aria-hidden />
        </IconButton>
      </div>
      <div
        role="grid"
        aria-label={label}
        className={clsx("grid grid-cols-7", popover && "gap-y-2 text-center")}
      >
        {WEEKDAYS.map((d, i) => (
          <span
            key={i}
            role="columnheader"
            className={clsx(
              "text-micro font-semibold text-text-2",
              popover ? "py-1" : "grid h-8 place-items-center",
            )}
          >
            {d}
          </span>
        ))}
        {days.map((day) => {
          const outside = !isSameMonth(day, month);
          if (popover && outside) {
            return (
              <span
                key={day.toISOString()}
                role="gridcell"
                aria-hidden
                className="h-8 w-9"
              />
            );
          }
          const disabled = isDisabled?.(day) ?? false;
          const selected = isSelected?.(day) ?? false;
          const mark = rangeMark?.(day) ?? null;
          const picked =
            selected || mark === "start" || mark === "end" || mark === "only";
          return (
            <span
              key={day.toISOString()}
              role="gridcell"
              className={clsx(
                "grid place-items-center",
                popover ? "" : "h-10",
                mark === "inside" && "bg-accent-tint",
                mark === "start" && "rounded-s-pill bg-accent-tint",
                mark === "end" && "rounded-e-pill bg-accent-tint",
              )}
            >
              <Pressable
                type="button"
                disabled={disabled}
                aria-label={popover ? undefined : format(day, "d MMMM yyyy")}
                aria-pressed={picked}
                onClick={() => onPick(day)}
                className={clsx(
                  "tnum grid cursor-pointer place-items-center rounded-pill",
                  popover ? "h-8 w-9 text-caption" : "size-9 text-body",
                  "transition-colors duration-120 ease-standard motion-reduce:transition-none",
                  picked
                    ? clsx(
                        "font-semibold text-on-accent",
                        popover ? "bg-accent-gradient" : "bg-accent",
                      )
                    : clsx(
                        outside ? "text-text-2" : "text-text",
                        "hover:bg-hover active:bg-pressed",
                      ),
                  isToday(day) &&
                    !picked &&
                    (popover ? "border border-border" : "border border-accent"),
                  "disabled:cursor-not-allowed disabled:text-text-2 disabled:opacity-40 disabled:hover:bg-transparent",
                )}
              >
                {day.getDate()}
              </Pressable>
            </span>
          );
        })}
      </div>
    </div>
  );
}
