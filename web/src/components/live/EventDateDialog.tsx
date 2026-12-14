"use client";

// Select Date (Figma): a designed month calendar in a centred dialog that
// picks the day of an event. No native date control.
import { Button } from "@/components/ui/Button";
import { ButtonGroup } from "@/components/ui/ButtonGroup";
import { MonthCalendar } from "@/components/ui/MonthCalendar";
import { useState } from "react";
import { parseYmd, ymd } from "@/components/ads/calendar-days";
import { Sheet } from "@/components/ui/Sheet";
import { useT } from "@/i18n/I18nProvider";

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
  return (
    <div className="flex flex-col gap-3">
      <MonthCalendar
        testId="event-date-calendar"
        label={t("Choose the day")}
        initialMonth={parseYmd(initial)}
        onPick={(day) => setPicked(ymd(day))}
        isDisabled={(day) => ymd(day) < today}
        isSelected={(day) => ymd(day) === picked}
      />
      <ButtonGroup className="justify-end">
        <Button kind="ghost" type="button" onClick={onCancel}>
          {t("Cancel")}
        </Button>
        <Button kind="primary" type="button" onClick={() => onApply(picked)}>
          {t("Done")}
        </Button>
      </ButtonGroup>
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
