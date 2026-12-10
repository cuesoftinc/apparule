"use client";

// Line fields of the creators (Figma "Input" and "Money Input"): a small
// bold label over a value on a hairline, with an optional prefix or unit and
// a helper line. A field that opens a dialog is a button with a chevron, never
// a native control.
import { Pressable } from "@/components/ui/Pressable";
import clsx from "clsx";
import { ChevronDown } from "lucide-react";
import {
  useId,
  useLayoutEffect,
  useRef,
  type InputHTMLAttributes,
  type ReactNode,
  type TextareaHTMLAttributes,
} from "react";

export function Field({
  label,
  htmlFor,
  helper,
  error,
  errorId,
  children,
  className,
}: {
  label: string;
  htmlFor?: string;
  helper?: ReactNode;
  error?: string | null;
  errorId?: string;
  children: ReactNode;
  className?: string;
}) {
  return (
    <div className={clsx("flex flex-col gap-1.5", className)}>
      <label htmlFor={htmlFor} className="text-micro font-semibold text-text">
        {label}
      </label>
      {children}
      {error ? (
        <p id={errorId} role="alert" className="text-micro text-error">
          {error}
        </p>
      ) : helper ? (
        <p className="text-micro text-text-2">{helper}</p>
      ) : null}
    </div>
  );
}

const LINE =
  "flex w-full items-center gap-2 border-0 border-b bg-transparent px-0 text-body text-text transition-colors duration-120 ease-standard motion-reduce:transition-none";

function line(error: boolean, disabled?: boolean) {
  return clsx(
    LINE,
    error
      ? "border-error"
      : "border-border focus-within:border-b-2 focus-within:border-accent",
    disabled && "opacity-40",
  );
}

export function LineInput({
  label,
  prefix,
  suffix,
  helper,
  error,
  className,
  fieldClassName = "h-[52px]",
  id,
  ...rest
}: {
  label: string;
  prefix?: string;
  suffix?: string;
  helper?: ReactNode;
  error?: string | null;
  fieldClassName?: string;
} & Omit<InputHTMLAttributes<HTMLInputElement>, "prefix">) {
  const auto = useId();
  const inputId = id ?? auto;
  return (
    <Field
      label={label}
      htmlFor={inputId}
      helper={helper}
      error={error}
      errorId={`${inputId}-error`}
      className={className}
    >
      <div className={clsx(line(!!error, rest.disabled), fieldClassName)}>
        {prefix ? (
          <span className="shrink-0 font-semibold text-text-2">{prefix}</span>
        ) : null}
        <input
          id={inputId}
          aria-invalid={error ? true : undefined}
          aria-describedby={error ? `${inputId}-error` : undefined}
          className="min-w-0 flex-1 bg-transparent leading-[21px] text-text outline-none placeholder:text-text-2 disabled:cursor-not-allowed"
          {...rest}
        />
        {suffix ? <span className="shrink-0 text-text-2">{suffix}</span> : null}
      </div>
    </Field>
  );
}

/** A caption that grows with its text and counts when it has a limit. */
export function LineArea({
  label,
  helper,
  error,
  className,
  fieldClassName = "min-h-[52px]",
  counter,
  id,
  ...rest
}: {
  label: string;
  helper?: ReactNode;
  error?: string | null;
  fieldClassName?: string;
  /** "46 of 300 characters". */
  counter?: string;
} & TextareaHTMLAttributes<HTMLTextAreaElement>) {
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
    <Field
      label={label}
      htmlFor={areaId}
      helper={counter ?? helper}
      error={error}
      errorId={`${areaId}-error`}
      className={className}
    >
      <div className={clsx(line(!!error), "items-start", fieldClassName)}>
        <textarea
          id={areaId}
          ref={area}
          rows={1}
          aria-invalid={error ? true : undefined}
          aria-describedby={error ? `${areaId}-error` : undefined}
          className="my-3.5 block w-full resize-none overflow-hidden bg-transparent leading-[21px] text-text outline-none placeholder:text-text-2"
          {...rest}
        />
      </div>
    </Field>
  );
}

/** A field that opens a dialog (the tagged look). */
export function DialogField({
  label,
  value,
  placeholder,
  onOpen,
  helper,
  className,
  fieldClassName = "h-[52px]",
}: {
  label: string;
  value: string | null;
  placeholder?: string;
  onOpen: () => void;
  helper?: ReactNode;
  className?: string;
  fieldClassName?: string;
}) {
  const id = useId();
  return (
    <Field label={label} htmlFor={id} helper={helper} className={className}>
      <Pressable
        id={id}
        type="button"
        aria-haspopup="dialog"
        aria-label={`${label}: ${value ?? placeholder ?? "none"}`}
        onClick={onOpen}
        className={clsx(
          LINE,
          "cursor-pointer justify-between border-border text-start hover:bg-hover active:bg-pressed focus-visible:border-b-2 focus-visible:border-accent",
          fieldClassName,
        )}
      >
        <span className={clsx("truncate", value === null && "text-text-2")}>
          {value ?? placeholder}
        </span>
        <ChevronDown size={18} className="shrink-0 text-text-2" aria-hidden />
      </Pressable>
    </Field>
  );
}
