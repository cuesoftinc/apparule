"use client";

// SessionRow — design.md §8.2b: context history (date + method chip +
// values + delete) / picker (radio select + freshness warning fresh /
// aging / stale) · state default / selected.
import { Pressable } from "./Pressable";
import clsx from "clsx";
import { FileDown, Trash2 } from "@/components/icons";
import type { MeasurementSession } from "@/models";
import { freshnessOf } from "@/models";
import { formatCm } from "@/lib/format";
import { useUnits } from "@/controllers/use-units";
import { humanizeMeasureName } from "./ManualMeasureRow";
import { StatusPill } from "./StatusPill";
import { useT } from "@/i18n/I18nProvider";
import { pickLocale } from "@/i18n/active";
import { N_ } from "@/i18n/marker";

export type SessionRowContext = "history" | "picker";

export interface SessionRowProps {
  session: MeasurementSession;
  context?: SessionRowContext;
  selected?: boolean;
  onSelect?: () => void;
  onDelete?: () => void;
  /** F2-9 per-session export (history context only): pdf/csv → signed URL. */
  onExport?: (format: "csv" | "pdf") => void;
  className?: string;
}

// Figma master (93:1158): sentence-case method chips.
const METHOD_LABEL: Record<string, string> = {
  mediapipe_2d: N_("Scan"),
  mediapipe_2d_v2: N_("Scan"),
  mediapipe_2d_v3: N_("Scan"),
  anny_fit_v1: N_("Scan"),
  smpl_v1: N_("Scan (3D)"),
  manual: N_("Manual"),
};

/** The method chip's words for a session: Scan, Scan (3D) or Manual. */
export function methodLabel(method: string): string {
  return METHOD_LABEL[method] ?? method;
}

export function SessionRow({
  session,
  context = "history",
  selected = false,
  onSelect,
  onDelete,
  onExport,
  className,
}: SessionRowProps) {
  const t = useT();
  const freshness = freshnessOf(session.created_at);
  const unit = useUnits().system === "metric" ? "cm" : "in";
  const values = session.measurements
    .slice(0, 3)
    .map((m) => `${humanizeMeasureName(m.name)} ${formatCm(m.value_cm, unit)}`)
    .join(" · ");

  const unitValues = session.measurements
    .slice(0, 2)
    .map(
      (m) =>
        `${humanizeMeasureName(m.name).toLowerCase()} ${formatCm(m.value_cm, unit)}`,
    )
    .join(" · ");

  const body = (
    <>
      {context === "picker" ? (
        <span
          data-testid="picker-radio"
          className={clsx(
            "grid size-6 shrink-0 place-items-center rounded-pill border-2",
            selected ? "border-accent" : "border-line-strong",
          )}
        >
          {selected ? <span className="size-3 rounded-pill bg-accent" /> : null}
        </span>
      ) : null}
      <div className="min-w-0 flex-1">
        <div className="flex items-center gap-2">
          <time
            dateTime={session.created_at}
            className="text-body font-semibold text-text"
          >
            {new Date(session.created_at).toLocaleDateString(
              pickLocale("en-NG"),
              {
                day: "numeric",
                month: "short",
                year: "numeric",
              },
            )}
          </time>
          {context === "picker" ? null : (
            <span className="rounded-pill border border-border px-2 py-0.5 text-micro font-semibold text-text-2">
              {METHOD_LABEL[session.method] ?? session.method}
            </span>
          )}
        </div>
        {context === "picker" ? (
          <p className="tnum mt-0.5 text-micro text-text-2">
            {METHOD_LABEL[session.method] ?? session.method} ·{" "}
            {session.measurements.length} {t("measurements ·")} {unitValues}
          </p>
        ) : (
          <p className="tnum mt-0.5 truncate text-caption text-text-2">
            {values}
          </p>
        )}
      </div>
      {context === "picker" ? <StatusPill status={freshness} /> : null}
    </>
  );

  if (context === "picker") {
    return (
      <Pressable
        type="button"
        role="radio"
        aria-checked={selected}
        onClick={onSelect}
        data-context={context}
        className={clsx(
          "flex w-full cursor-pointer items-center gap-3 border-b border-border px-4 py-3.5 text-start",
          "transition-colors duration-120 ease-standard motion-reduce:transition-none",
          selected ? "bg-accent-tint" : "hover:bg-hover active:bg-pressed",
          className,
        )}
      >
        {body}
      </Pressable>
    );
  }

  return (
    <div
      data-context={context}
      className={clsx(
        "flex w-full items-center gap-3 border-b border-border p-4",
        className,
      )}
    >
      {body}
      {onExport ? (
        // F2-9: per-session export, both documented formats (api.md §2).
        <span className="flex shrink-0 items-center gap-1">
          <FileDown size={16} aria-hidden className="text-text-2" />
          <Pressable
            type="button"
            aria-label={t("Export session as CSV")}
            onClick={() => onExport("csv")}
            className="text-caption font-semibold text-link"
          >
            {t("CSV")}
          </Pressable>
          <span aria-hidden className="text-caption text-text-2">
            ·
          </span>
          <Pressable
            type="button"
            aria-label={t("Export session as PDF")}
            onClick={() => onExport("pdf")}
            className="text-caption font-semibold text-link"
          >
            {t("PDF")}
          </Pressable>
        </span>
      ) : null}
      <Pressable
        type="button"
        aria-label={t("Delete session")}
        onClick={onDelete}
        className="shrink-0 text-text-2 hover:text-error"
      >
        <Trash2 size={18} />
      </Pressable>
    </div>
  );
}
