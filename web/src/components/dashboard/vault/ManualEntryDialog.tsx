"use client";

// Figma file A, Web pages 07 "Enter Measurements": the ft in or cm switch,
// height (required) and weight (optional, R130), then the template's fields
// on hairlines. Values already in the
// vault are filled in; a value outside the usual range asks for a
// double-check and never blocks the save (flows/vault.md §2).
import { useEffect, useState } from "react";
import { isFloorLength, MEASURE_HELP, MEASURE_HOWTO } from "./measure-howto";
import { readMeasureDraft, writeMeasureDraft } from "@/lib/measure-draft";
import { CM_PER_IN } from "@/lib/format";
import {
  heightCmFromText,
  heightTextFromCm,
  heightTextTouched,
  type HeightText,
  type UnitSystem,
} from "@/lib/height";
import {
  MANUAL_TEMPLATES,
  type MeasurementTemplate,
} from "@/models/entities/measurement";
import { humanizeMeasureName } from "@/components/ui/ManualMeasureRow";
import { Banner } from "@/components/ui/Banner";
import { Button } from "@/components/ui/Button";
import { weightKgFromText, weightTextFromKg } from "@/lib/weight";
import { UnitSwitch } from "@/components/ui/UnitSwitch";
import { HeightField, WeightField } from "./fields";
import { UnitField } from "@/components/ui/FormFields";
import { useT } from "@/i18n/I18nProvider";
import { tNow } from "@/i18n/marker";
import { Sheet } from "@/components/ui/Sheet";

export const unitWord = (system: UnitSystem) =>
  system === "metric" ? "cm" : "in";

export const round1 = (n: number) => Math.round(n * 10) / 10;

export const cmToText = (cm: number, system: UnitSystem) =>
  round1(system === "metric" ? cm : cm / CM_PER_IN).toFixed(1);

export const textToCm = (text: string, system: UnitSystem): number | null => {
  if (text.trim() === "") return null;
  const n = Number(text);
  if (!Number.isFinite(n) || n <= 0) return null;
  return system === "metric" ? n : n * CM_PER_IN;
};

/** Whether the field still shows the value it opened with, in the unit on screen. */
export const isUntouched = (
  text: string,
  initialCm: number | undefined,
  system: UnitSystem,
): boolean => initialCm !== undefined && text === cmToText(initialCm, system);

/** The non-blocking out-of-range advisory, in the unit the person types. */
export function manualAdvisory(
  cm: number | null,
  min: number,
  max: number,
  system: UnitSystem,
): string | undefined {
  if (cm === null || (cm >= min && cm <= max)) return undefined;
  const range =
    system === "metric"
      ? tNow("{min}–{max} cm", { min: min, max: max })
      : tNow("{round1}–{round12} in", {
          round1: round1(min / CM_PER_IN),
          round12: round1(max / CM_PER_IN),
        });
  return tNow("Double-check this one — outside the usual {range}.", {
    range: range,
  });
}

export interface ManualEntrySave {
  measurements: { name: string; value_cm: number; to_floor?: boolean }[];
  /** Required: a manual session with a height also builds the 3D body. */
  heightCm: number;
  weightKg: number | null;
}

export function ManualEntryDialog({
  open,
  onOpenChange,
  template,
  system,
  onSystemChange,
  initialValuesCm,
  initialHeightCm,
  forClient = false,
  draftScope,
  initialToFloor = [],
  typedAt,
  onSave,
}: {
  open: boolean;
  onOpenChange: (open: boolean) => void;
  template: MeasurementTemplate;
  system: UnitSystem;
  onSystemChange: (system: UnitSystem) => void;
  /** Latest typed value per field name, in cm; never a photo reading. */
  initialValuesCm: Record<string, number>;
  initialHeightCm: number | null;
  /** A designer typing for a client: the weight hint says "their". */
  forClient?: boolean;
  /** The draft this form keeps on the device (measureDraftScope). */
  draftScope: string | null;
  /** When the newest typed set was saved: an older draft is dropped. */
  typedAt?: string;
  /** Lengths among the initial values that were taken to the floor. */
  initialToFloor?: readonly string[];
  onSave: (entry: ManualEntrySave) => Promise<void>;
}) {
  const t = useT();
  const [draft] = useState(() => readMeasureDraft(draftScope, typedAt));
  // What is still to measure comes first; the order holds while typing.
  const [metrics] = useState(() =>
    [...MANUAL_TEMPLATES[template]].sort(
      (a, b) =>
        Number(initialValuesCm[a.name] !== undefined) -
        Number(initialValuesCm[b.name] !== undefined),
    ),
  );
  const [values, setValues] = useState<Record<string, string>>(() =>
    Object.fromEntries(
      metrics
        .map((m) => ({
          name: m.name,
          cm: draft?.valuesCm[m.name] ?? initialValuesCm[m.name],
        }))
        .filter((m) => m.cm !== undefined)
        .map((m) => [m.name, cmToText(m.cm!, system)]),
    ),
  );
  const [height, setHeight] = useState<HeightText>(() =>
    heightTextFromCm(draft?.heightCm ?? initialHeightCm),
  );
  const [weight, setWeight] = useState("");
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);

  const heightCm = heightCmFromText(height, system);
  const heightInvalid = heightCm === null && heightTextTouched(height, system);
  const weightKg = weightKgFromText(weight, system);
  const weightInvalid = weight.trim() !== "" && weightKg === null;
  const entered = metrics.flatMap((m) => {
    const text = values[m.name] ?? "";
    const cm = textToCm(text, system);
    if (cm === null) return [];
    const initial = initialValuesCm[m.name];
    // Inches round a value left as it was: it goes back as it came, with what was known of it.
    const untouched = isUntouched(text, initial, system);
    const value_cm = untouched ? initial : round1(cm);
    const toFloor = untouched
      ? initialToFloor.includes(m.name)
      : !forClient && isFloorLength(m.name);
    return [{ name: m.name, value_cm, ...(toFloor ? { to_floor: true } : {}) }];
  });
  // Kept as typed, once a value differs from what the form opened with.
  const typedNow = Object.fromEntries(
    entered
      .filter((m) => m.value_cm !== initialValuesCm[m.name])
      .map((m) => [m.name, m.value_cm]),
  );
  const draftText = JSON.stringify(typedNow);
  useEffect(() => {
    // Nothing typed, or taken back: no draft, or the mistake would return.
    writeMeasureDraft(
      draftScope,
      draftText === "{}"
        ? null
        : {
            valuesCm: JSON.parse(draftText) as Record<string, number>,
            heightCm,
          },
    );
  }, [draftScope, draftText, heightCm]);
  const canSave =
    entered.length > 0 && heightCm !== null && !weightInvalid && !busy;

  const switchSystem = (next: UnitSystem) => {
    // The same physical values read in the other unit.
    setValues((prev) =>
      Object.fromEntries(
        Object.entries(prev).map(([name, text]) => {
          const initial = initialValuesCm[name];
          const cm = isUntouched(text, initial, system)
            ? initial!
            : textToCm(text, system);
          return [name, cm === null ? text : cmToText(cm, next)];
        }),
      ),
    );
    if (heightCm !== null) setHeight(heightTextFromCm(heightCm));
    if (weightKg !== null) setWeight(weightTextFromKg(weightKg, next));
    onSystemChange(next);
  };

  const save = async () => {
    if (!canSave || heightCm === null) return;
    setBusy(true);
    setError(null);
    try {
      await onSave({ measurements: entered, heightCm, weightKg });
      writeMeasureDraft(draftScope, null);
      onOpenChange(false);
    } catch {
      setError("Couldn’t save the session — try again.");
    } finally {
      setBusy(false);
    }
  };

  return (
    <Sheet
      centered
      bare
      open={open}
      onOpenChange={onOpenChange}
      title={t("Enter Measurements")}
      testId="manual-entry-dialog"
    >
      <form
        className="flex flex-col"
        onSubmit={(e) => {
          e.preventDefault();
          void save();
        }}
      >
        <div className="flex max-h-[min(520px,calc(100dvh-220px))] flex-col gap-4 overflow-y-auto px-page py-4">
          {error ? <Banner tone="error">{error}</Banner> : null}
          <UnitSwitch system={system} onChange={switchSystem} />
          <HeightField
            system={system}
            text={height}
            onTextChange={setHeight}
            invalid={heightInvalid}
            testId="manual-height"
          />
          <WeightField
            system={system}
            text={weight}
            onTextChange={setWeight}
            invalid={weightInvalid}
            forClient={forClient}
            testId="manual-weight"
          />
          {forClient ? null : (
            <p className="text-body text-text-2">{t(MEASURE_HELP)}</p>
          )}
          {metrics.map((metric) => {
            const cm = textToCm(values[metric.name] ?? "", system);
            const advisory = manualAdvisory(cm, metric.min, metric.max, system);
            return (
              <div key={metric.name} className="flex flex-col gap-1">
                <UnitField
                  label={humanizeMeasureName(metric.name)}
                  unit={unitWord(system)}
                  value={values[metric.name] ?? ""}
                  onChange={(text) =>
                    setValues((prev) => ({ ...prev, [metric.name]: text }))
                  }
                  testId={`manual-${metric.name}`}
                />
                {!forClient && MEASURE_HOWTO[metric.name] ? (
                  <p
                    data-testid={`howto-${metric.name}`}
                    className="text-caption text-text-2"
                  >
                    {t(MEASURE_HOWTO[metric.name]!)}
                  </p>
                ) : null}
                {advisory ? (
                  <p role="status" className="text-caption text-warn-text">
                    {advisory}
                  </p>
                ) : null}
              </div>
            );
          })}
        </div>
        <div className="grid grid-cols-2 gap-4 border-t border-border p-4">
          <Button kind="secondary" onClick={() => onOpenChange(false)}>
            {t("Cancel")}
          </Button>
          <Button
            kind="primary"
            type="submit"
            disabled={!canSave}
            loading={busy}
            data-testid="manual-save"
          >
            {t("Save Measurements")}
          </Button>
        </div>
      </form>
    </Sheet>
  );
}
