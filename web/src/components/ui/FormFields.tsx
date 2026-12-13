"use client";

// FormFields — labelled boxed fields for the forms that need a prefix, a
// suffix unit, a growing caption or a dialog trigger: TextField, TextAreaField
// (auto-grow, optional counter), UnitField (value with a trailing unit) and
// DialogField (a field that opens a designed dialog; never a native control).
// All use the Input frame: boxed, rounded-card, 2 px accent focus.
import clsx from "clsx";
import { ChevronDown } from "@/components/icons";
import {
  useId,
  useLayoutEffect,
  useRef,
  type InputHTMLAttributes,
  type ReactNode,
  type TextareaHTMLAttributes,
} from "react";
import { FormRow } from "./FormRow";
import { BareInput, BareTextarea, fieldFrame } from "./Input";
import { Pressable } from "./Pressable";

type Note = { helper?: ReactNode; error?: string | null };

export function TextField({
  label,
  prefix,
  suffix,
  helper,
  error,
  className,
  id,
  ...rest
}: {
  label: string;
  prefix?: string;
  suffix?: string;
  className?: string;
} & Note &
  Omit<InputHTMLAttributes<HTMLInputElement>, "prefix" | "className">) {
  const auto = useId();
  const inputId = id ?? auto;
  return (
    <FormRow
      label={label}
      htmlFor={inputId}
      helper={helper}
      error={error ?? undefined}
      className={className}
    >
      <div className={fieldFrame(!!error, !!rest.disabled)}>
        {prefix ? (
          <span className="shrink-0 font-semibold text-text-2">{prefix}</span>
        ) : null}
        <BareInput
          id={inputId}
          aria-invalid={error ? true : undefined}
          className="flex-1"
          {...rest}
        />
        {suffix ? <span className="shrink-0 text-text-2">{suffix}</span> : null}
      </div>
    </FormRow>
  );
}

/** A field whose value carries a trailing unit (cm, ft, in). */
export function UnitField({
  label,
  unit,
  value,
  onChange,
  hideLabel,
  invalid,
  testId,
  ariaLabel,
  inputMode = "decimal",
  className,
}: {
  label: string;
  unit: string;
  value: string;
  onChange: (value: string) => void;
  hideLabel?: boolean;
  invalid?: boolean;
  testId?: string;
  ariaLabel?: string;
  inputMode?: "decimal" | "numeric";
  className?: string;
}) {
  const id = useId();
  return (
    <div className={clsx("flex min-w-0 flex-1 flex-col gap-1", className)}>
      <label
        htmlFor={id}
        className={clsx(
          "text-body font-semibold text-text",
          hideLabel && "sr-only",
        )}
      >
        {label}
      </label>
      <div className={fieldFrame(!!invalid, false)}>
        <BareInput
          id={id}
          inputMode={inputMode}
          autoComplete="off"
          value={value}
          aria-label={ariaLabel}
          aria-invalid={invalid || undefined}
          data-testid={testId}
          onChange={(e) => onChange(e.target.value)}
          className="flex-1"
        />
        <span aria-hidden className="shrink-0 text-body text-text-2">
          {unit}
        </span>
      </div>
    </div>
  );
}

/** A caption that grows with its text and counts when it has a limit. */
export function TextAreaField({
  label,
  helper,
  error,
  className,
  counter,
  id,
  ...rest
}: {
  label: string;
  className?: string;
  /** "46 of 300 characters". */
  counter?: string;
} & Note &
  Omit<TextareaHTMLAttributes<HTMLTextAreaElement>, "className">) {
  const auto = useId();
  const areaId = id ?? auto;
  const area = useRef<HTMLTextAreaElement>(null);
  useLayoutEffect(() => {
    const node = area.current;
    if (!node) return;
    node.style.height = "auto";
    node.style.height = `${node.scrollHeight}px`;
  }, [rest.value]);
  return (
    <FormRow
      label={label}
      htmlFor={areaId}
      helper={counter ?? helper}
      error={error ?? undefined}
      className={className}
    >
      <div className={fieldFrame(!!error, !!rest.disabled, true)}>
        <BareTextarea
          id={areaId}
          ref={area}
          rows={1}
          aria-invalid={error ? true : undefined}
          className="block w-full overflow-hidden"
          {...rest}
        />
      </div>
    </FormRow>
  );
}

/** A field that opens a dialog (dates, time, currency, the tagged look). */
export function DialogField({
  label,
  value,
  placeholder,
  onOpen,
  helper,
  error,
  className,
  ariaLabel,
}: {
  label: string;
  value: string | null;
  placeholder?: string;
  onOpen: () => void;
  className?: string;
  ariaLabel?: string;
} & Note) {
  const id = useId();
  const shown: ReactNode = value ?? placeholder;
  return (
    <FormRow
      label={label}
      htmlFor={id}
      helper={helper}
      error={error ?? undefined}
      className={className}
    >
      <Pressable
        id={id}
        aria-haspopup="dialog"
        aria-label={ariaLabel ?? `${label}: ${value ?? placeholder ?? "none"}`}
        onClick={onOpen}
        className={clsx(
          fieldFrame(!!error, false),
          "w-full justify-between text-start hover:bg-hover active:bg-pressed",
        )}
      >
        <span
          className={clsx("tnum truncate", value === null && "text-text-2")}
        >
          {shown}
        </span>
        <ChevronDown size={18} className="shrink-0 text-text-2" aria-hidden />
      </Pressable>
    </FormRow>
  );
}
