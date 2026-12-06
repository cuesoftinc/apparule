"use client";

// The step's primary button, full width (Figma "Continue").
import { Button } from "@/components/ui/Button";
import type { ReactNode } from "react";

export function AdsContinue({
  onClick,
  disabled,
  loading,
  children = "Continue",
}: {
  onClick: () => void;
  disabled?: boolean;
  loading?: boolean;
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
    </div>
  );
}
