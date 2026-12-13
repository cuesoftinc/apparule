"use client";

// The line every upload shows while the safety check starts after a quiet spell.
import { SAFETY_STARTING_LINE } from "@/models/repositories/upload";
import { useT } from "@/i18n/I18nProvider";

export function SafetyStartingLine({ className }: { className?: string }) {
  const t = useT();
  return (
    <p
      role="status"
      data-testid="safety-starting"
      className={className ?? "text-caption text-text-2"}
    >
      {t(SAFETY_STARTING_LINE)}
    </p>
  );
}
