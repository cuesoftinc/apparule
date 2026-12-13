"use client";

// Input — design.md §8.2 + §8.2b extension: kind text / numeric+unit-toggle
// (cm-in) / search / textarea (0–500 counter) / currency (currency symbol prefix, tabular
// numerals) · state default / focus / error / disabled.
// MI-13: the cm/in unit toggle flips with a 200ms x-rotation.
import {
  useId,
  useState,
  type InputHTMLAttributes,
  type Ref,
  type TextareaHTMLAttributes,
} from "react";
import clsx from "clsx";
import { Search } from "@/components/icons";
import { currencySymbol } from "@/lib/format";
import { useT } from "@/i18n/I18nProvider";

export type InputKind = "text" | "numeric" | "search" | "textarea" | "currency";
export type MeasureUnit = "cm" | "in";

interface BaseProps {
  kind?: InputKind;
  error?: string;
  /** Red border without a message (the message sits in a Field). */
  invalid?: boolean;
  className?: string;
}

export interface InputProps
  extends
    BaseProps,
    Omit<InputHTMLAttributes<HTMLInputElement>, "className" | "kind"> {
  /** numeric kind: controlled unit + toggle callback (MI-13). */
  unit?: MeasureUnit;
  onUnitChange?: (unit: MeasureUnit) => void;
  ref?: Ref<HTMLInputElement>;
  /** textarea kind uses TextareaProps instead; currency kind uses CurrencyInputProps. */
  kind?: Exclude<InputKind, "textarea" | "currency">;
  currency?: never;
}

/** The currency kind always names its currency: no field falls back to naira. */
export interface CurrencyInputProps
  extends
    BaseProps,
    Omit<InputHTMLAttributes<HTMLInputElement>, "className" | "kind"> {
  kind: "currency";
  /** ISO 4217 code whose symbol prefixes the field. */
  currency: string;
  unit?: never;
  onUnitChange?: never;
  ref?: Ref<HTMLInputElement>;
}

export interface TextareaProps
  extends
    BaseProps,
    Omit<TextareaHTMLAttributes<HTMLTextAreaElement>, "className"> {
  kind: "textarea";
  maxLength?: number;
  ref?: Ref<HTMLTextAreaElement>;
  /** Hide the 0 to max counter. */
  counter?: boolean;
}

// Figma master (40:76): focus = 2px accent border, error = 1.5px error
// border, disabled = 40% opacity on the whole field.
export const fieldFrame = (
  error: boolean,
  disabled: boolean,
  multiline = false,
) =>
  clsx(
    "flex rounded-card bg-bg-elev px-3 transition-colors duration-120 ease-standard",
    multiline ? "flex-col items-start gap-2 py-3" : "h-11 items-center gap-2",
    // the 2 px focus border takes 1 px from the padding, so nothing inside the field moves
    "focus-within:border-2 focus-within:border-accent-start focus-within:px-[calc(0.75rem-1px)] motion-reduce:transition-none",
    error ? "border-[1.5px] border-error" : "border border-border",
    disabled && "opacity-40",
  );

export function Input(props: InputProps | CurrencyInputProps | TextareaProps) {
  const errorId = useId();
  const { kind = "text", error, invalid, className } = props;
  const bad = !!error || !!invalid;

  if (props.kind === "textarea") {
    // omit the wrapper-level props from what reaches the <textarea>
    /* eslint-disable @typescript-eslint/no-unused-vars */
    const {
      kind: _kind,
      error: _error,
      invalid: _invalid,
      className: _cn,
      counter = true,
      maxLength = 500,
      ...rest
    } = props;
    /* eslint-enable @typescript-eslint/no-unused-vars */
    const length = String(rest.value ?? "").length;
    return (
      <div
        className={clsx("flex flex-col gap-1", className)}
        data-kind="textarea"
      >
        <div className={fieldFrame(bad, !!rest.disabled, true)}>
          <textarea
            rows={3}
            maxLength={maxLength}
            aria-invalid={bad ? true : undefined}
            aria-describedby={error ? errorId : undefined}
            className="min-h-16 w-full resize-y bg-transparent text-body text-text outline-none placeholder:text-text-2"
            {...rest}
          />
          {/* Figma master: counter sits inside the field, bottom-right. */}
          {counter ? (
            <div className="flex w-full justify-end text-micro">
              <span
                className={clsx("tnum", bad ? "text-error" : "text-text-2")}
              >
                {length}/{maxLength}
              </span>
            </div>
          ) : null}
        </div>
        {error ? (
          <span id={errorId} className="text-caption text-error">
            {error}
          </span>
        ) : null}
      </div>
    );
  }

  // omit the wrapper-level props from what reaches the <input>
  /* eslint-disable @typescript-eslint/no-unused-vars */
  const {
    kind: _kind,
    error: _error,
    invalid: _invalid,
    className: _cn,
    unit,
    onUnitChange,
    disabled,
    currency,
    ...rest
  } = props;
  /* eslint-enable @typescript-eslint/no-unused-vars */

  return (
    <div className={clsx("flex flex-col gap-1", className)} data-kind={kind}>
      <div className={fieldFrame(bad, !!disabled)}>
        {kind === "search" ? (
          <Search size={18} className="shrink-0 text-text-2" aria-hidden />
        ) : null}
        {kind === "currency" && currency !== undefined ? (
          <span className="shrink-0 text-body font-semibold text-text-2">
            {currencySymbol(currency)}
          </span>
        ) : null}
        <input
          type={
            kind === "numeric" || kind === "currency"
              ? "text"
              : kind === "search"
                ? "search"
                : "text"
          }
          inputMode={
            kind === "numeric" || kind === "currency" ? "decimal" : undefined
          }
          disabled={disabled}
          aria-invalid={bad ? true : undefined}
          aria-describedby={error ? errorId : undefined}
          className={clsx(
            "w-full bg-transparent text-body text-text outline-none placeholder:text-text-2",
            (kind === "numeric" || kind === "currency") && "tnum",
          )}
          {...rest}
        />
        {kind === "numeric" && unit && onUnitChange ? (
          <UnitToggle
            unit={unit}
            onUnitChange={onUnitChange}
            disabled={disabled}
          />
        ) : null}
      </div>
      {error ? (
        <span id={errorId} className="text-caption text-error">
          {error}
        </span>
      ) : null}
    </div>
  );
}

/** MI-13 cm/in toggle — flips with a 3D x-rotation, 200ms.
 * Figma master (40:19): segmented pill on a border-token track; the active
 * unit fills with the text token, the inactive one reads as text-2. */
function UnitToggle({
  unit,
  onUnitChange,
  disabled,
}: {
  unit: MeasureUnit;
  onUnitChange: (unit: MeasureUnit) => void;
  disabled?: boolean;
}) {
  const t = useT();
  const [flipping, setFlipping] = useState(false);
  return (
    <button
      type="button"
      disabled={disabled}
      aria-label={t("Switch units (currently {unit})", { unit: unit })}
      onClick={() => {
        setFlipping(true);
        onUnitChange(unit === "cm" ? "in" : "cm");
        setTimeout(() => setFlipping(false), 200);
      }}
      className={clsx(
        "flex shrink-0 items-center gap-0.5 rounded-pill bg-border p-0.5",
        "transition-transform duration-200 ease-standard [transform-style:preserve-3d]",
        flipping && "[transform:rotateX(360deg)]",
        "motion-reduce:transition-none motion-reduce:[transform:none]",
      )}
    >
      {(["cm", "in"] as const).map((u) => (
        <span
          key={u}
          className={clsx(
            "rounded-pill px-2 py-0.5 text-micro font-semibold",
            u === unit ? "bg-text text-bg" : "text-text-2",
          )}
        >
          {u}
        </span>
      ))}
    </button>
  );
}

/** BareInput — the field inside a bespoke bar (composer, search bar): the
 * same type as Input, no frame; the bar owns the box. */
export function BareInput({
  className,
  type = "text",
  ...rest
}: InputHTMLAttributes<HTMLInputElement> & { ref?: Ref<HTMLInputElement> }) {
  return (
    <input
      type={type}
      className={clsx(
        "min-w-0 text-body text-text outline-none placeholder:text-text-2 disabled:cursor-not-allowed",
        className,
      )}
      {...rest}
    />
  );
}

/** MediaInput — BareInput for text over a photograph. */
export function MediaInput({
  className,
  type = "text",
  ...rest
}: InputHTMLAttributes<HTMLInputElement> & { ref?: Ref<HTMLInputElement> }) {
  return (
    <input
      type={type}
      className={clsx(
        "min-w-0 text-body text-on-media outline-none placeholder:text-on-media-soft disabled:cursor-not-allowed",
        className,
      )}
      {...rest}
    />
  );
}

/** FileInput — the hidden native file picker behind a Button or Pressable. */
export function FileInput({
  className,
  ...rest
}: Omit<InputHTMLAttributes<HTMLInputElement>, "type"> & {
  ref?: Ref<HTMLInputElement>;
}) {
  return <input type="file" className={clsx("hidden", className)} {...rest} />;
}

/** RangeInput — the slider (accent track). */
export function RangeInput({
  className,
  ...rest
}: Omit<InputHTMLAttributes<HTMLInputElement>, "type"> & {
  ref?: Ref<HTMLInputElement>;
}) {
  return (
    <input
      type="range"
      className={clsx("w-full cursor-pointer accent-accent", className)}
      {...rest}
    />
  );
}

/** BareTextarea — BareInput's multi-line twin. */
export function BareTextarea({
  className,
  ...rest
}: TextareaHTMLAttributes<HTMLTextAreaElement> & {
  ref?: Ref<HTMLTextAreaElement>;
}) {
  return (
    <textarea
      className={clsx(
        "min-w-0 resize-none text-body text-text outline-none placeholder:text-text-2 disabled:cursor-not-allowed",
        className,
      )}
      {...rest}
    />
  );
}

/** MediaTextarea — BareTextarea for text over a photograph. */
export function MediaTextarea({
  className,
  ...rest
}: TextareaHTMLAttributes<HTMLTextAreaElement> & {
  ref?: Ref<HTMLTextAreaElement>;
}) {
  return (
    <textarea
      className={clsx(
        "min-w-0 resize-none text-body text-on-media outline-none placeholder:text-on-media-soft disabled:cursor-not-allowed",
        className,
      )}
      {...rest}
    />
  );
}
