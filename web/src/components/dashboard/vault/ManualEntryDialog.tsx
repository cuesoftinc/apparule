"use client";

// Figma file A, Web pages 07 "Enter Measurements": the ft in or cm switch,
// height (required) and weight (optional, R130), then the template's fields
// on hairlines. Values already in the
// vault are filled in; a value outside the usual range asks for a
// double-check and never blocks the save (flows/vault.md §2).
import { useState } from "react";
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
  measurements: { name: string; value_cm: number }[];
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
  onSave: (entry: ManualEntrySave) => Promise<void>;
}) {
  const t = useT();
  const metrics = MANUAL_TEMPLATES[template];
  const [values, setValues] = useState<Record<string, string>>(() =>
    Object.fromEntries(
      metrics
        .filter((m) => initialValuesCm[m.name] !== undefined)
        .map((m) => [m.name, cmToText(initialValuesCm[m.name]!, system)]),
    ),
  );
  const [height, setHeight] = useState<HeightText>(() =>
    heightTextFromCm(initialHeightCm),
  );
  const [weight, setWeight] = useState("");
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);

  const heightCm = heightCmFromText(height, system);
  const heightInvalid = heightCm === null && heightTextTouched(height, system);
  const weightKg = weightKgFromText(weight, system);
  const weightInvalid = weight.trim() !== "" && weightKg === null;
  const entered = metrics.flatMap((m) => {
    const cm = textToCm(values[m.name] ?? "", system);
    return cm === null ? [] : [{ name: m.name, value_cm: round1(cm) }];
  });
  const canSave =
    entered.length > 0 && heightCm !== null && !weightInvalid && !busy;

  const switchSystem = (next: UnitSystem) => {
    // The same physical values read in the other unit.
    setValues((prev) =>
      Object.fromEntries(
        Object.entries(prev).map(([name, text]) => {
          const cm = textToCm(text, system);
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
