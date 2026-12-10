"use client";

// Line fields of the campaign steps (Figma): a small bold label over an
// underlined value. A field that opens a dialog (currency, dates, time) is a
// button with a chevron, never a native control.
import { Pressable } from "@/components/ui/Pressable";
import clsx from "clsx";
import { ChevronDown } from "lucide-react";
import type { InputHTMLAttributes, ReactNode } from "react";
import { useId } from "react";

export function FieldShell({
  label,
  htmlFor,
  hint,
  error,
  errorId,
  children,
  className,
}: {
  label: string;
  htmlFor?: string;
  errorId?: string;
  hint?: ReactNode;
  error?: string | null;
  children: ReactNode;
  className?: string;
}) {
  return (
    <div className={clsx("flex flex-col", className)}>
      <label htmlFor={htmlFor} className="text-caption font-semibold text-text">
        {label}
      </label>
      {children}
      {error ? (
        <p id={errorId} role="alert" className="mt-1 text-caption text-error">
          {error}
        </p>
      ) : hint ? (
        <p className="mt-1 text-caption text-text-2">{hint}</p>
      ) : null}
    </div>
  );
}

const LINE =
  "flex h-12 w-full items-center justify-between gap-2 border-0 border-b bg-transparent px-0 text-text transition-colors duration-120 ease-standard motion-reduce:transition-none";

const VALUE = { lg: "text-body-lg", md: "text-body" } as const;

/** The value's size: lg is the campaign steps, md the live and events forms. */
export type FieldSize = keyof typeof VALUE;

export function LineInput({
  label,
  prefix,
  hint,
  error,
  className,
  id,
  valueSize = "lg",
  ...rest
}: {
  label: string;
  prefix?: string;
  hint?: ReactNode;
  error?: string | null;
  valueSize?: FieldSize;
} & Omit<InputHTMLAttributes<HTMLInputElement>, "prefix">) {
  const auto = useId();
  const inputId = id ?? auto;
  return (
    <FieldShell
      label={label}
      htmlFor={inputId}
      hint={hint}
      error={error}
      className={className}
    >
      <div
        className={clsx(
          LINE,
          VALUE[valueSize],
          error
            ? "border-error"
            : "border-border focus-within:border-b-2 focus-within:border-accent",
        )}
      >
        {prefix ? (
          <span className="shrink-0 font-semibold text-text-2">{prefix}</span>
        ) : null}
        <input
          id={inputId}
          aria-invalid={error ? true : undefined}
          className={clsx(
            "min-w-0 flex-1 bg-transparent text-text outline-none placeholder:text-text-2",
            VALUE[valueSize],
          )}
          {...rest}
        />
      </div>
    </FieldShell>
  );
}

export function DialogField({
  label,
  value,
  onOpen,
  error,
  hint,
  className,
  ariaLabel,
  valueSize = "lg",
}: {
  label: string;
  value: string;
  onOpen: () => void;
  error?: string | null;
  hint?: ReactNode;
  className?: string;
  ariaLabel?: string;
  valueSize?: FieldSize;
}) {
  const id = useId();
  return (
    <FieldShell
      label={label}
      htmlFor={id}
      error={error}
      errorId={`${id}-error`}
      hint={hint}
      className={className}
    >
      <Pressable
        id={id}
        type="button"
        aria-haspopup="dialog"
        aria-label={ariaLabel ?? `${label}: ${value}`}
        aria-describedby={error ? `${id}-error` : undefined}
        onClick={onOpen}
        className={clsx(
          LINE,
          VALUE[valueSize],
          "cursor-pointer text-start hover:bg-hover active:bg-pressed",
          error
            ? "border-error"
            : "border-border focus-visible:border-b-2 focus-visible:border-accent",
        )}
      >
        <span className="tnum truncate">{value}</span>
        <ChevronDown size={18} className="shrink-0 text-text-2" aria-hidden />
      </Pressable>
    </FieldShell>
  );
}
