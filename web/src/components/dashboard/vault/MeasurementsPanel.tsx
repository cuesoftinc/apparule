"use client";

// Right column of the vault (Figma file A, Web pages 07 "Your Measurements"):
// the confidence banner, the Women and Men sets, the in and cm switch, one
// row per field, Save to Vault, the privacy line with Download My Data and
// Delete All. From 744 a left-aligned section title; Help sits on the page
// header there and on the phone header below 744.
import { Pressable } from "@/components/ui/Pressable";
import clsx from "clsx";
import { Check, ChevronLeft, ChevronRight, CircleAlert } from "lucide-react";
import Link from "next/link";
import type { UnitSystem } from "@/lib/height";
import {
  MANUAL_TEMPLATES,
  type Measurement,
  type MeasurementTemplate,
} from "@/models/entities/measurement";
import { humanizeMeasureName } from "@/components/ui/ManualMeasureRow";
import { SectionTitle } from "@/components/dashboard/page-scaffold";
import { DialogAction } from "./DialogAction";
import { accuracyText, LOW_CONFIDENCE, valueText } from "./vault-data";
import { SUPPORT_PATH } from "@/lib/support";
import { CAPTURE_PHOTOS_NOTE } from "@/lib/account-deletion";
import { useT } from "@/i18n/I18nProvider";

export const HELP_HREF = SUPPORT_PATH;
export const ACCOUNT_DATA_HREF = "/dashboard/settings/account";

const PILL =
  "h-9 min-w-12 cursor-pointer rounded-pill px-4 text-caption font-semibold transition-colors duration-120 ease-standard motion-reduce:transition-none";

export function Pill({
  selected,
  onClick,
  children,
  label,
}: {
  selected: boolean;
  onClick: () => void;
  children: string;
  label?: string;
}) {
  return (
    <Pressable
      type="button"
      aria-pressed={selected}
      aria-label={label}
      onClick={onClick}
      className={clsx(
        PILL,
        selected
          ? "bg-accent-start/14 text-text"
          : "text-text-2 hover:bg-border/40 active:bg-border/70",
      )}
    >
      {children}
    </Pressable>
  );
}

/** The phone header: back arrow, title and Help, above the summary card. */
export function MeasurementsHeader({
  onBack,
  className,
}: {
  onBack: () => void;
  className: string;
}) {
  const t = useT();
  return (
    <header className={clsx("-mb-3 h-[54px] items-center", className)}>
      <Pressable
        type="button"
        onClick={onBack}
        aria-label={t("Back")}
        className="-ms-1 grid size-9 cursor-pointer place-items-center rounded-pill text-text transition-colors duration-120 ease-standard hover:bg-border/40 active:bg-border/70 motion-reduce:transition-none"
      >
        <ChevronLeft size={24} aria-hidden />
      </Pressable>
      <h1 className="flex-1 text-center text-body-lg font-semibold text-text">
        {t("Your Measurements")}
      </h1>
      <VaultHelpLink className="max-sm:invisible" />
    </header>
  );
}

/** Help, on the phone header and on the page header from 744. */
export function VaultHelpLink({ className }: { className?: string }) {
  const t = useT();
  return (
    <a
      href={HELP_HREF}
      target="_blank"
      rel="noreferrer"
      className={clsx(
        "cursor-pointer rounded-card px-2 py-1 text-body font-semibold text-accent-text transition-colors duration-120 ease-standard hover:bg-hover hover:underline active:bg-pressed motion-reduce:transition-none",
        className,
      )}
    >
      {t("Help")}
    </a>
  );
}

export interface MeasurementsPanelProps {
  template: MeasurementTemplate;
  onTemplateChange: (template: MeasurementTemplate) => void;
  system: UnitSystem;
  onSystemChange: (system: UnitSystem) => void;
  values: Map<string, Measurement>;
  /** Confidence read of the scan on show, null for tape values. */
  confidence: { lowCount: number } | null;
  /** R38: the scan on show was measured without a weight. */
  lessAccurate?: boolean;
  onRowClick: () => void;
  canSave: boolean;
  saving: boolean;
  onSave: () => void;
}

export function MeasurementsPanel({
  template,
  onTemplateChange,
  system,
  onSystemChange,
  values,
  confidence,
  lessAccurate = false,
  onRowClick,
  canSave,
  saving,
  onSave,
}: MeasurementsPanelProps) {
  const t = useT();
  const metrics = MANUAL_TEMPLATES[template];
  return (
    <section
      aria-label={t("Your measurements")}
      className="flex min-w-0 flex-col gap-4"
      data-testid="measurements-panel"
    >
      <SectionTitle className="hidden md:flex">
        {t("Your Measurements")}
      </SectionTitle>

      {confidence ? (
        <div
          data-testid="confidence-summary"
          className="flex items-center gap-3 rounded-card border border-border bg-bg-elev p-3"
        >
          <span
            aria-hidden
            data-testid="confidence-glyph"
            data-glyph={confidence.lowCount > 0 ? "alert" : "check"}
            className={clsx(
              "grid size-9 shrink-0 place-items-center rounded-pill",
              confidence.lowCount > 0
                ? "bg-tight-tint text-tight"
                : "bg-fits-tint text-success",
            )}
          >
            {confidence.lowCount > 0 ? (
              <CircleAlert size={18} />
            ) : (
              <Check size={18} />
            )}
          </span>
          <div className="flex min-w-0 flex-col">
            <span
              className={clsx(
                "text-body font-semibold",
                confidence.lowCount > 0
                  ? "text-warn-text"
                  : "text-success-text",
              )}
            >
              {confidence.lowCount === 0
                ? t("High Confidence")
                : confidence.lowCount === 1
                  ? t("1 Field to Verify")
                  : t("{lowCount} Fields to Verify", {
                      lowCount: confidence.lowCount,
                    })}
            </span>
            <span className="text-caption text-text-2">
              {confidence.lowCount === 0
                ? t(
                    "Most fields are within {accuracy}. Check the sleeve with a tape for best accuracy.",
                    { accuracy: accuracyText(system) },
                  )
                : t("Check these with a tape for best accuracy.")}
            </span>
          </div>
        </div>
      ) : null}

      {lessAccurate ? (
        <p
          data-testid="less-accurate"
          className="rounded-card border border-border bg-bg-elev px-3 py-2 text-caption text-text-2"
        >
          {t("Less accurate without weight")}
        </p>
      ) : null}

      <div className="flex items-center justify-between gap-2">
        <div
          role="group"
          aria-label={t("Measurement set")}
          className="flex gap-1"
        >
          <Pill
            selected={template === "women"}
            onClick={() => onTemplateChange("women")}
          >
            {t("Women")}
          </Pill>
          <Pill
            selected={template === "men"}
            onClick={() => onTemplateChange("men")}
          >
            {t("Men")}
          </Pill>
        </div>
        <div role="group" aria-label={t("Unit")} className="flex gap-1">
          <Pill
            selected={system === "imperial"}
            onClick={() => onSystemChange("imperial")}
            label={t("Inches")}
          >
            {t("in")}
          </Pill>
          <Pill
            selected={system === "metric"}
            onClick={() => onSystemChange("metric")}
            label={t("Centimetres")}
          >
            {t("cm")}
          </Pill>
        </div>
      </div>

      <ul
        data-testid="vault-grid"
        // every row in the page's own scroll: no inner scroll box that hides
        // rows with nothing to show they are there
        className="flex flex-col"
      >
        {metrics.map((metric) => {
          const m = values.get(metric.name);
          const low =
            m?.confidence !== null &&
            m?.confidence !== undefined &&
            m.confidence < LOW_CONFIDENCE;
          const name = humanizeMeasureName(metric.name);
          const text = valueText(m?.value_cm, system);
          return (
            <li key={metric.name} className="border-b border-border">
              <Pressable
                type="button"
                onClick={onRowClick}
                data-testid={`measure-row-${metric.name}`}
                aria-label={t(
                  low
                    ? "{name} {text}, verify with a tape, view history"
                    : "{name} {text}, view history",
                  { name, text },
                )}
                // from 744 the names start on the column's edge; the hover
                // band keeps its 4 px past it
                className="flex min-h-[46px] w-full cursor-pointer items-center gap-2 px-1 py-3 text-start transition-colors duration-120 ease-standard hover:bg-border/30 active:bg-border/50 motion-reduce:transition-none md:-mx-1 md:w-[calc(100%+0.5rem)]"
              >
                <span className="text-body text-text">{name}</span>
                {low ? (
                  <span
                    aria-hidden
                    data-testid="low-confidence"
                    className="size-2 rounded-pill bg-warn"
                  />
                ) : null}
                <span className="grow" />
                <span className="text-body tabular-nums text-text-2">
                  {text}
                </span>
                <ChevronRight
                  size={18}
                  aria-hidden
                  className="shrink-0 text-text-2"
                />
              </Pressable>
            </li>
          );
        })}
      </ul>

      <DialogAction
        kind="primary"
        disabled={!canSave}
        loading={saving}
        onClick={onSave}
        data-testid="save-to-vault"
        size="lg"
        className="w-full"
      >
        {t("Save to Vault")}
      </DialogAction>

      <p className="text-caption text-text-2">
        {t(
          "Your measurements are private. Only a designer you send a request to sees a snapshot.",
        )}{" "}
        {CAPTURE_PHOTOS_NOTE}
      </p>
      <div className="flex flex-wrap items-center gap-4">
        <Link
          href={ACCOUNT_DATA_HREF}
          className="cursor-pointer px-3 text-body font-semibold text-accent-text transition-colors duration-120 ease-standard hover:underline active:opacity-70 motion-reduce:transition-none md:-ms-3"
        >
          {t("Download My Data")}
        </Link>
        <Link
          href={ACCOUNT_DATA_HREF}
          className="inline-flex h-10 cursor-pointer items-center rounded-card bg-error px-5 text-body font-semibold text-on-accent transition-[filter] duration-120 ease-standard hover:brightness-95 active:brightness-90 motion-reduce:transition-none"
        >
          {t("Delete All")}
        </Link>
      </div>
    </section>
  );
}
