"use client";

// The shared "measurements are estimates" line, shown wherever a person sees
// their measurements: capture results, the Vault panel and an order snapshot.
import clsx from "clsx";
import { useT } from "@/i18n/I18nProvider";

export function AccuracyDisclaimer({ className }: { className?: string }) {
  const t = useT();
  return (
    <p
      data-testid="accuracy-disclaimer"
      className={clsx("text-caption text-text-2", className)}
    >
      {t("measureAccuracyDisclaimer")}
    </p>
  );
}

/** Stands above values read from photos, so nobody cuts cloth on them unchecked. */
export function PhotoEstimateNote({ className }: { className?: string }) {
  const t = useT();
  return (
    <p
      data-testid="photo-estimate"
      className={clsx("text-caption text-warn-text", className)}
    >
      {t("measurePhotoEstimate")}
    </p>
  );
}
