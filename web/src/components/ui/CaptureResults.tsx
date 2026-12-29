"use client";

// CaptureResults — design.md §8.2b chrome: header (confidence summary) +
// MeasurementCard stagger list slot + "Save to Vault" gradient / "Retake"
// quiet (pages.md C6). MI-12: results cards stagger-in 60ms apart;
// reduced motion renders them static.
import { Children, type ReactNode } from "react";
import clsx from "clsx";
import { Button } from "./Button";
import { useT } from "@/i18n/I18nProvider";
import { AccuracyDisclaimer, PhotoEstimateNote } from "./AccuracyDisclaimer";

export interface CaptureResultsProps {
  /** Per-measurement confidence values (capture-qc.md §4) for the summary. */
  confidences: number[];
  /** MeasurementCard instances — the stagger list slot. */
  children: ReactNode;
  onSave: () => void;
  onRetake: () => void;
  saving?: boolean;
  className?: string;
}

export function CaptureResults({
  confidences,
  children,
  onSave,
  onRetake,
  saving = false,
  className,
}: CaptureResultsProps) {
  const t = useT();
  const count = confidences.length;
  const lowCount = confidences.filter((c) => c < 0.7).length;
  const mean =
    count > 0 ? confidences.reduce((sum, c) => sum + c, 0) / count : 0;

  return (
    <div className={clsx("flex flex-col gap-4", className)}>
      {/* Figma master (65:612): title + confidence pill header, stacked
          cards, Save (gradient, wide) beside Retake (quiet). */}
      <header className="flex items-center justify-between gap-3">
        <h2 className="text-body-lg font-semibold text-text">
          {t("Your measurements")}
        </h2>
        <span
          data-testid="confidence-summary"
          title={t(
            count === 1
              ? "{count} measurement · {percent}% average confidence"
              : "{count} measurements · {percent}% average confidence",
            { count, percent: Math.round(mean * 100) },
          )}
          className={clsx(
            "inline-flex h-6 items-center rounded-pill px-2 text-micro font-semibold",
            lowCount > 0
              ? "bg-warn/14 text-warn-text"
              : "bg-fits-tint text-success-text",
          )}
        >
          {lowCount > 0
            ? t("{lowCount} low confidence", { lowCount: lowCount })
            : t("High confidence")}
        </span>
      </header>

      <PhotoEstimateNote />
      <div className="flex flex-col gap-3">
        {Children.map(children, (child, i) => (
          <div
            style={{ animationDelay: `${i * 60}ms` }}
            className="animate-[rise-in_250ms_var(--ap-ease-standard)_both] motion-reduce:animate-none"
          >
            {child}
          </div>
        ))}
      </div>

      <div className="flex gap-2">
        <Button
          kind="primary"
          loading={saving}
          onClick={onSave}
          className="flex-1"
        >
          {t("Save to Vault")}
        </Button>
        <Button kind="secondary" disabled={saving} onClick={onRetake}>
          {t("Retake")}
        </Button>
      </div>
      <AccuracyDisclaimer />
    </div>
  );
}
