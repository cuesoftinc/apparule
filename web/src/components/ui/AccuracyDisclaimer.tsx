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
