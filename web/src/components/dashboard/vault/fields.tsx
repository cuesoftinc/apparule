"use client";

// Underline fields of the vault dialogs (Figma file A, Web pages 07): a label
// above, the value on a hairline, the unit as a trailing label; the height
// field adds the ft in or cm switch above it (C68).
import { Pressable } from "@/components/ui/Pressable";
import clsx from "clsx";
import { useId } from "react";
import {
  heightRangeText,
  type HeightText,
  type UnitSystem,
} from "@/lib/height";
import { weightRangeText } from "@/lib/weight";
import { useT } from "@/i18n/I18nProvider";

const UNDERLINE =
  "peer h-12 w-full bg-transparent pe-10 text-body-lg text-text outline-none placeholder:text-text-2 focus-visible:outline-none";

/** The underline under a field: hairline, accent on focus, error when invalid. */
function underlineClass(invalid: boolean) {
  return clsx(
    "relative border-b transition-colors duration-120 ease-standard motion-reduce:transition-none",
    invalid
      ? "border-error"
      : "border-border focus-within:border-accent-start hover:border-text-2",
  );
}

export function UnderlineField({
  label,
  unit,
  value,
  onChange,
  invalid = false,
  inputMode = "decimal",
  ariaLabel,
  hideLabel = false,
  testId,
}: {
  label: string;
  unit: string;
  value: string;
  onChange: (value: string) => void;
  invalid?: boolean;
  inputMode?: "decimal" | "numeric";
  ariaLabel?: string;
  hideLabel?: boolean;
  testId?: string;
}) {
  const id = useId();
  return (
    <div className="flex min-w-0 flex-1 flex-col gap-1">
      <label
        htmlFor={id}
        className={clsx(
          "text-caption font-semibold text-text",
          hideLabel && "sr-only",
        )}
      >
        {label}
      </label>
      <div className={underlineClass(invalid)}>
        <input
          id={id}
          type="text"
          inputMode={inputMode}
          autoComplete="off"
          value={value}
          aria-label={ariaLabel}
          aria-invalid={invalid || undefined}
          data-testid={testId}
          onChange={(e) => onChange(e.target.value)}
          className={UNDERLINE}
        />
        <span
          aria-hidden
          className="pointer-events-none absolute end-0 top-1/2 -translate-y-1/2 text-body text-text-2"
        >
          {unit}
        </span>
      </div>
    </div>
  );
}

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
        <Pressable
          key={value}
          type="button"
          aria-pressed={system === value}
          onClick={() => onChange(value)}
          className={clsx(
            "h-9 min-w-12 cursor-pointer rounded-pill px-4 text-caption font-semibold transition-colors duration-120 ease-standard motion-reduce:transition-none",
            system === value
              ? "bg-accent-start/14 text-text"
              : "text-text-2 hover:bg-border/40 active:bg-border/70",
          )}
        >
          {label}
        </Pressable>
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
          <UnderlineField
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
            <UnderlineField
              label={t("Feet")}
              hideLabel
              unit="ft"
              value={text.ft}
              invalid={invalid}
              inputMode="numeric"
              onChange={(ft) => onTextChange({ ...text, ft })}
              testId={`${testId}-ft`}
            />
            <UnderlineField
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
      <UnderlineField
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
