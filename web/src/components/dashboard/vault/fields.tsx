"use client";

// Underline fields of the vault dialogs (Figma file A, Web pages 07): a label
// above, the value on a hairline, the unit as a trailing label; the height
// field adds the ft in or cm switch above it (C68).
import { Chip } from "@/components/ui/Chip";
import { UnitField } from "@/components/ui/FormFields";
import clsx from "clsx";
import { useId } from "react";
import {
  heightRangeText,
  type HeightText,
  type UnitSystem,
} from "@/lib/height";
import { weightRangeText } from "@/lib/weight";
import { useT } from "@/i18n/I18nProvider";

/** The ft in and cm switch (C68): two chips, one pressed. */
export function UnitSwitch({
  system,
  onChange,
}: {
  system: UnitSystem;
  onChange: (system: UnitSystem) => void;
}) {
  const t = useT();
  return (
    <div role="group" aria-label={t("Height unit")} className="flex gap-1">
      {(
        [
          ["imperial", "ft in"],
          ["metric", "cm"],
        ] as const
      ).map(([value, label]) => (
        <Chip
          key={value}
          kind={system === value ? "selected" : "default"}
          label={label}
          onClick={() => onChange(value)}
        />
      ))}
    </div>
  );
}

export function HeightField({
  system,
  text,
  onTextChange,
  invalid,
  testId = "height-field",
}: {
  system: UnitSystem;
  text: HeightText;
  onTextChange: (next: HeightText) => void;
  /** Show the range line in the error tone and underline the boxes red. */
  invalid: boolean;
  testId?: string;
}) {
  const t = useT();
  const hintId = useId();
  return (
    <div className="flex flex-col gap-1" data-testid={testId}>
      <span className="text-caption font-semibold text-text">
        {t("Height")}
      </span>
      <div
        role="group"
        aria-label={t("Height")}
        aria-describedby={hintId}
        className="flex gap-4"
      >
        {system === "metric" ? (
          <UnitField
            label={t("Height in centimetres")}
            hideLabel
            unit="cm"
            value={text.cm}
            invalid={invalid}
            onChange={(cm) => onTextChange({ ...text, cm })}
            testId={`${testId}-cm`}
          />
        ) : (
          <>
            <UnitField
              label={t("Feet")}
              hideLabel
              unit="ft"
              value={text.ft}
              invalid={invalid}
              inputMode="numeric"
              onChange={(ft) => onTextChange({ ...text, ft })}
              testId={`${testId}-ft`}
            />
            <UnitField
              label={t("Inches")}
              hideLabel
              unit="in"
              value={text.inches}
              invalid={invalid}
              inputMode="numeric"
              onChange={(inches) => onTextChange({ ...text, inches })}
              testId={`${testId}-in`}
            />
          </>
        )}
      </div>
      <p
        id={hintId}
        role={invalid ? "alert" : undefined}
        className={clsx("text-caption", invalid ? "text-error" : "text-text-2")}
      >
        {heightRangeText(system)}
      </p>
    </div>
  );
}

/** R38: the optional weight beside the height; blank is valid. */
export function WeightField({
  system,
  text,
  onTextChange,
  invalid,
  testId = "weight-field",
  forClient = false,
}: {
  /** A designer entering a client's weight: "their", not "your". */
  forClient?: boolean;
  system: UnitSystem;
  text: string;
  onTextChange: (next: string) => void;
  /** Typed but outside the range: the line turns to the error tone. */
  invalid: boolean;
  testId?: string;
}) {
  const t = useT();
  const hintId = useId();
  return (
    <div className="flex flex-col gap-1" data-testid={testId}>
      <span className="text-caption font-semibold text-text">
        {t("Weight (Optional)")}
      </span>
      <UnitField
        label={t("Weight")}
        hideLabel
        unit={system === "metric" ? "kg" : "lb"}
        value={text}
        invalid={invalid}
        onChange={onTextChange}
        testId={`${testId}-input`}
      />
      <p
        id={hintId}
        role={invalid ? "alert" : undefined}
        className={clsx("text-caption", invalid ? "text-error" : "text-text-2")}
      >
        {invalid
          ? t("Enter a weight from {range}.", {
              range: weightRangeText(system),
            })
          : forClient
            ? t("Optional. Adds accuracy to their girth measures.")
            : t("Optional. Adds accuracy to your girth measures.")}
      </p>
    </div>
  );
}
