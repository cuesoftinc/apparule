"use client";

// The step's primary button, full width (Figma "Continue").
import { Button } from "@/components/ui/Button";
import type { ReactNode } from "react";
import { N_ } from "@/i18n/marker";

export function AdsContinue({
  onClick,
  disabled,
  loading,
  hint,
  children = N_("Continue"),
}: {
  onClick: () => void;
  disabled?: boolean;
  loading?: boolean;
  /** Says why Continue is disabled. */
  hint?: ReactNode;
  children?: ReactNode;
}) {
  return (
    <div className="mt-8">
      <Button
        className="w-full"
        onClick={onClick}
        disabled={disabled}
        loading={loading}
      >
        {children}
      </Button>
      {disabled && hint ? (
        <p className="mt-2 text-center text-caption text-text-2">{hint}</p>
      ) : null}
    </div>
  );
}
