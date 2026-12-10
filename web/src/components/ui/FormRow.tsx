// FormRow — design.md §8.2: label + control + helper/error · state
// default / focus / error / disabled (profile & settings editors).
// State lives on the wrapped control; the row provides layout + copy.
import { useId, type ReactNode } from "react";
import clsx from "clsx";
import { useT } from "@/i18n/I18nProvider";

export interface FormRowProps {
  label: string;
  /** Ties the label to the control. */
  htmlFor?: string;
  helper?: ReactNode;
  error?: string;
  required?: boolean;
  children: ReactNode;
  className?: string;
}

export function FormRow({
  label,
  htmlFor,
  helper,
  error,
  required = false,
  children,
  className,
}: FormRowProps) {
  const t = useT();
  return (
    <div
      className={clsx("flex flex-col gap-2", className)}
      data-error={!!error || undefined}
    >
      <label htmlFor={htmlFor} className="text-body font-semibold text-text">
        {label}
        {/* Figma master (74:801) draws no required marker — announce it
            to assistive tech only. */}
        {required ? <span className="sr-only"> {t("(required)")}</span> : null}
      </label>
      {children}
      {error ? (
        <p className="text-caption text-error">{error}</p>
      ) : helper ? (
        <p className="text-caption text-text-2">{helper}</p>
      ) : null}
    </div>
  );
}

/** Field — FormRow with the control's id and note id supplied: label above,
 * the boxed control (Input, Select, DateInput), helper or error below. */
export function Field({
  label,
  helper,
  error,
  children,
  className,
}: {
  label: string;
  helper?: ReactNode;
  error?: string;
  children: (ids: { id: string; describedBy: string | undefined }) => ReactNode;
  className?: string;
}) {
  const id = useId();
  const noteId = `${id}-note`;
  const note = error ?? helper;
  return (
    <div className={clsx("flex flex-col gap-1.5", className)}>
      <label htmlFor={id} className="text-caption font-semibold text-text">
        {label}
      </label>
      {children({ id, describedBy: note ? noteId : undefined })}
      {note ? (
        <p
          id={noteId}
          className={clsx("text-caption", error ? "text-error" : "text-text-2")}
        >
          {note}
        </p>
      ) : null}
    </div>
  );
}
