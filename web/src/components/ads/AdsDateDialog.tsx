"use client";

// Select Dates (Figma): a designed month calendar in a centred dialog that
// picks the first and the last day of the run. No native date control.
import { Button } from "@/components/ui/Button";
import { ButtonGroup } from "@/components/ui/ButtonGroup";
import { MonthCalendar } from "@/components/ui/MonthCalendar";
import { useState } from "react";
import { Sheet } from "@/components/ui/Sheet";
import { addDaysYmd, parseYmd, ymd } from "./calendar-days";
import { useT } from "@/i18n/I18nProvider";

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
  const lastAllowed = end === null ? addDaysYmd(start, MAX_RUN_DAYS) : null;
  return (
    <div className="flex flex-col gap-3">
      <MonthCalendar
        testId="date-range-calendar"
        label={t("Choose the run dates")}
        initialMonth={parseYmd(start)}
        onPick={(day) => onPick(ymd(day))}
        isDisabled={(day) => {
          const id = ymd(day);
          return (
            id < today ||
            (lastAllowed !== null && id > lastAllowed && id !== start)
          );
        }}
        rangeMark={(day) => {
          const id = ymd(day);
          if (id === start) return end !== null ? "start" : "only";
          if (end !== null && id === end) return "end";
          if (end !== null && id > start && id < end) return "inside";
          return null;
        }}
      />
      <ButtonGroup className="justify-end">
        <Button kind="ghost" type="button" onClick={onCancel}>
          {t("Cancel")}
        </Button>
        <Button
          kind="primary"
          type="button"
          onClick={onDone}
          disabled={end === null}
        >
          {t("Done")}
        </Button>
      </ButtonGroup>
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
