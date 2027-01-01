"use client";

// The values of the session picked in the history sheet (flows/vault.md §2):
// each measure with its value in use, a "Corrected" chip once a tape value
// stands in for the scan, and the scan's original read under it. A scan's
// measure offers Correct: a tape value, held to 10 to 200 cm and checked
// against the advisory range without blocking the save. A correction is
// appended; the original is kept.
import { useState } from "react";
import { CM_PER_IN } from "@/lib/format";
import type { UnitSystem } from "@/lib/height";
import {
  MANUAL_TEMPLATES,
  type MeasurementSession,
  type MeasurementTemplate,
} from "@/models/entities/measurement";
import { measureLabel } from "@/components/ui/ManualMeasureRow";
import {
  LessCertainDot,
  LessCertainNote,
} from "@/components/ui/AccuracyDisclaimer";
import { Banner } from "@/components/ui/Banner";
import { Button } from "@/components/ui/Button";
import { UnitField } from "@/components/ui/FormFields";
import { useT } from "@/i18n/I18nProvider";
import { tNow } from "@/i18n/marker";
import {
  cmToText,
  manualAdvisory,
  round1,
  isUntouched,
  textToCm,
  unitWord,
} from "./ManualEntryDialog";
import {
  isCorrection,
  sessionReads,
  valueText,
  type MeasureRead,
} from "./vault-data";
import { isFloorLength, MEASURE_HOWTO } from "./measure-howto";
import { PillBadge } from "@/components/ui/StatusPill";

/** The API holds a value to 10 to 200 cm (flows/vault.md §2). */
export const CORRECTION_MIN_CM = 10;
export const CORRECTION_MAX_CM = 200;

/** The advisory range of a measure: the chosen set first, then the other. */
export function advisoryRange(
  name: string,
  template: MeasurementTemplate,
): { min: number; max: number } | null {
  const other: MeasurementTemplate = template === "women" ? "men" : "women";
  for (const set of [template, other]) {
    const spec = MANUAL_TEMPLATES[set].find((m) => m.name === name);
    if (spec) return { min: spec.min, max: spec.max };
  }
  return null;
}

/** The blocking line for a value the API would refuse, in the person's unit. */
export function correctionError(
  cm: number | null,
  system: UnitSystem,
): string | undefined {
  if (cm !== null && cm >= CORRECTION_MIN_CM && cm <= CORRECTION_MAX_CM)
    return undefined;
  // The shown bounds round inward, so a value typed as shown is accepted.
  const min =
    system === "metric"
      ? CORRECTION_MIN_CM
      : Math.ceil((CORRECTION_MIN_CM / CM_PER_IN) * 10) / 10;
  const max =
    system === "metric"
      ? CORRECTION_MAX_CM
      : Math.floor((CORRECTION_MAX_CM / CM_PER_IN) * 10) / 10;
  return tNow("Enter a value between {min} and {max}.", {
    min: `${min} ${unitWord(system)}`,
    max: `${max} ${unitWord(system)}`,
  });
}

export interface HistoryValuesProps {
  session: MeasurementSession;
  system: UnitSystem;
  template: MeasurementTemplate;
  /** Appends a tape value for one measure; rejects when it could not be saved. */
  onCorrect: (
    session: MeasurementSession,
    correction: { name: string; value_cm: number; to_floor?: boolean },
  ) => Promise<void>;
}

export function HistoryValues({
  session,
  system,
  template,
  onCorrect,
}: HistoryValuesProps) {
  const t = useT();
  const [editing, setEditing] = useState<string | null>(null);
  // A scan is corrected with a tape; a tape entry is entered again instead.
  const canCorrect = session.method !== "manual";
  const reads = sessionReads(session);
  return (
    <section
      aria-label={t("Values")}
      data-testid="history-values"
      className="flex flex-col pt-2"
    >
      <h3 className="px-2 pb-1 text-body font-semibold text-text">
        {t("Values")}
      </h3>
      <LessCertainNote
        values={reads.map((r) => r.current)}
        className="px-2 pb-1"
      />
      <ul className="flex flex-col">
        {reads.map((read) => (
          <li key={read.name} className="border-b border-border">
            <ValueRow
              // a new session starts every row closed
              key={`${session.id}-${read.name}`}
              read={read}
              session={session}
              system={system}
              template={template}
              canCorrect={canCorrect}
              editing={editing === read.name}
              onEdit={(open) => setEditing(open ? read.name : null)}
              onCorrect={onCorrect}
            />
          </li>
        ))}
      </ul>
    </section>
  );
}

function ValueRow({
  read,
  session,
  system,
  template,
  canCorrect,
  editing,
  onEdit,
  onCorrect,
}: {
  read: MeasureRead;
  session: MeasurementSession;
  system: UnitSystem;
  template: MeasurementTemplate;
  canCorrect: boolean;
  editing: boolean;
  onEdit: (open: boolean) => void;
  onCorrect: HistoryValuesProps["onCorrect"];
}) {
  const t = useT();
  const [text, setText] = useState("");
  const [busy, setBusy] = useState(false);
  const [failed, setFailed] = useState(false);
  const name = measureLabel(read.current);
  const corrected = isCorrection(read.current);
  const cm = textToCm(text, system);
  const range = advisoryRange(read.name, template);
  const blocking = text.trim() === "" ? undefined : correctionError(cm, system);
  const advisory =
    range && !blocking
      ? manualAdvisory(cm, range.min, range.max, system)
      : undefined;
  const canSave = cm !== null && !blocking && !busy;

  const open = () => {
    setText(cmToText(read.current.value_cm, system));
    setFailed(false);
    onEdit(true);
  };

  const save = async () => {
    if (cm === null || !canSave) return;
    setBusy(true);
    setFailed(false);
    try {
      // Saved as it stood, a value keeps what was known of it.
      const untouched = isUntouched(text, read.current.value_cm, system);
      const toFloor = untouched
        ? read.current.to_floor
        : isFloorLength(read.name);
      await onCorrect(session, {
        name: read.name,
        value_cm: untouched ? read.current.value_cm : round1(cm),
        ...(toFloor ? { to_floor: true } : {}),
      });
      onEdit(false);
    } catch {
      setFailed(true);
    } finally {
      setBusy(false);
    }
  };

  if (editing) {
    return (
      <form
        data-testid={`correct-form-${read.name}`}
        className="flex flex-col gap-2 px-2 py-3"
        onSubmit={(e) => {
          e.preventDefault();
          void save();
        }}
      >
        {failed ? (
          <Banner tone="error">
            {t("Couldn’t save the correction — try again.")}
          </Banner>
        ) : null}
        <UnitField
          label={name}
          unit={unitWord(system)}
          value={text}
          onChange={setText}
          invalid={blocking !== undefined}
          testId={`correct-${read.name}`}
        />
        {MEASURE_HOWTO[read.name] ? (
          <p className="text-caption text-text-2">
            {t(MEASURE_HOWTO[read.name]!)}
          </p>
        ) : null}
        {blocking ? (
          <p role="alert" className="text-caption text-error">
            {blocking}
          </p>
        ) : null}
        {advisory ? (
          <p role="status" className="text-caption text-warn-text">
            {advisory}
          </p>
        ) : null}
        <div className="flex gap-2">
          <Button kind="secondary" size="sm" onClick={() => onEdit(false)}>
            {t("Cancel")}
          </Button>
          <Button
            kind="primary"
            size="sm"
            type="submit"
            disabled={!canSave}
            loading={busy}
            data-testid={`correct-save-${read.name}`}
          >
            {t("Save Correction")}
          </Button>
        </div>
      </form>
    );
  }

  return (
    <div
      data-testid={`history-value-${read.name}`}
      className="flex items-center gap-2 px-2 py-3"
    >
      <span className="flex min-w-0 flex-1 flex-col">
        <span className="flex items-center gap-2">
          <span className="text-body text-text">{name}</span>
          {corrected ? (
            <PillBadge
              data-testid={`corrected-chip-${read.name}`}
              tone="accent"
            >
              {t("Corrected")}
            </PillBadge>
          ) : null}
          {read.current.less_certain ? <LessCertainDot /> : null}
        </span>
        {read.original ? (
          <span
            data-testid={`original-${read.name}`}
            className="text-caption text-text-2"
          >
            {t("Original {value}", {
              value: valueText(read.original.value_cm, system),
            })}
          </span>
        ) : null}
      </span>
      <span className="text-body tabular-nums text-text-2">
        {valueText(read.current.value_cm, system)}
      </span>
      {canCorrect ? (
        <Button
          kind="secondary"
          size="sm"
          onClick={open}
          aria-label={t("Correct {name}", { name })}
          data-testid={`correct-${read.name}-open`}
        >
          {t("Correct")}
        </Button>
      ) : null}
    </div>
  );
}
