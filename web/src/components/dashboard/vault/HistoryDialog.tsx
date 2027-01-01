"use client";

// Figma file A, Web pages 07 "Measurement History": one radio row per
// session (date, method, count, two headline values in the page's unit), an
// Active pill on the one session the vault uses (the newest), Delete This
// Session under the list, and a skeleton while the list loads.
import { Pressable } from "@/components/ui/Pressable";
import clsx from "clsx";
import { Play, Trash2 } from "@/components/icons";
import type { UnitSystem } from "@/lib/height";
import type { MeasurementSession } from "@/models";
import type { MeasurementTemplate } from "@/models/entities/measurement";
import { PagedFooter } from "@/components/ui/PagedFooter";
import type { MorePagesView } from "@/controllers/use-more-pages";
import { HistoryValues, type HistoryValuesProps } from "./HistoryValues";
import { currentMeasurements, valueText } from "./vault-data";
import { useT } from "@/i18n/I18nProvider";
import { Sheet } from "@/components/ui/Sheet";

export function sessionSummary(
  session: MeasurementSession,
  system: UnitSystem,
): string {
  // A correction stands in for the read it corrects: it is one measurement.
  const reads = currentMeasurements(session);
  const value = (name: string) => reads.find((m) => m.name === name)?.value_cm;
  const bust = value("bust") ?? value("chest");
  const parts = [
    session.method === "manual" ? "Manual" : "Scan",
    `${reads.length} measurements`,
  ];
  // One line has no room for the mark: a less certain shoulder is read in the set itself.
  const shoulder = reads.some((m) => m.name === "shoulder" && m.less_certain)
    ? undefined
    : value("shoulder");
  if (shoulder !== undefined)
    parts.push(`shoulder ${valueText(shoulder, system)}`);
  if (bust !== undefined) parts.push(`bust ${valueText(bust, system)}`);
  return parts.join(" · ");
}

export interface HistoryDialogProps {
  open: boolean;
  onOpenChange: (open: boolean) => void;
  sessions: MeasurementSession[];
  loading: boolean;
  /** The unit the page shows. */
  system: UnitSystem;
  /** The session the vault uses (the newest complete one). */
  activeId: string | null;
  selectedId: string | null;
  onSelect: (id: string) => void;
  onDelete: (session: MeasurementSession) => void;
  onExport: (session: MeasurementSession, format: "csv" | "pdf") => void;
  /** The measurement set the ranges of a correction come from. */
  template?: MeasurementTemplate;
  /** Appends a tape value for one measure; the values section shows when given. */
  onCorrect?: HistoryValuesProps["onCorrect"];
  /** Older sessions: they load as the end of the list scrolls in. */
  more?: MorePagesView;
}

const LINK_ROW =
  "inline-flex h-9 cursor-pointer items-center gap-2 rounded-card px-2 text-body font-medium transition-colors duration-120 ease-standard hover:bg-border/30 active:bg-border/50 motion-reduce:transition-none";

export function HistoryDialog({
  open,
  onOpenChange,
  sessions,
  loading,
  system,
  activeId,
  selectedId,
  onSelect,
  onDelete,
  onExport,
  template = "women",
  onCorrect,
  more,
}: HistoryDialogProps) {
  const t = useT();
  const selected = sessions.find((s) => s.id === selectedId) ?? null;
  return (
    <Sheet
      centered
      bare
      open={open}
      onOpenChange={onOpenChange}
      title={t("Measurement History")}
      testId="history-dialog"
    >
      {loading ? (
        <ul
          aria-busy="true"
          data-testid="history-loading"
          className="flex flex-col gap-4 px-8 py-8"
        >
          {[0, 1, 2].map((i) => (
            <li key={i} className="flex items-center gap-4">
              <span className="size-[52px] shrink-0 rounded-card bg-border/50" />
              <span className="flex flex-col gap-2">
                <span className="h-3 w-40 rounded-card bg-border/50" />
                <span className="h-3 w-24 rounded-card bg-border/50" />
              </span>
            </li>
          ))}
        </ul>
      ) : sessions.length === 0 ? (
        <p className="px-6 py-8 text-body text-text-2">
          {t("No sessions yet.")}
        </p>
      ) : (
        <div className="flex flex-col px-page pb-3 pt-2">
          <ul
            role="radiogroup"
            aria-label={t("Measurement sessions")}
            className="flex flex-col"
            data-testid="history-list"
          >
            {sessions.map((session) => {
              const checked = session.id === selectedId;
              return (
                <li key={session.id} className="border-b border-border">
                  <Pressable
                    type="button"
                    role="radio"
                    aria-checked={checked}
                    onClick={() => onSelect(session.id)}
                    className={clsx(
                      "flex w-full cursor-pointer items-center gap-4 px-2 py-4 text-start transition-colors duration-120 ease-standard motion-reduce:transition-none",
                      checked
                        ? "bg-accent-start/10"
                        : "hover:bg-border/30 active:bg-border/50",
                    )}
                  >
                    <span
                      aria-hidden
                      className={clsx(
                        "grid size-6 shrink-0 place-items-center rounded-pill border-2",
                        checked ? "border-accent-start" : "border-text-2/50",
                      )}
                    >
                      {checked ? (
                        <span className="size-3 rounded-pill bg-accent-start" />
                      ) : null}
                    </span>
                    <span className="flex min-w-0 flex-1 flex-col">
                      <span className="text-body font-semibold text-text">
                        {formatSessionDate(session.created_at)}
                      </span>
                      <span className="line-clamp-2 text-caption text-text-2">
                        {sessionSummary(session, system)}
                      </span>
                    </span>
                    {session.id === activeId ? (
                      <span
                        data-testid="history-active"
                        className="inline-flex h-7 shrink-0 items-center gap-1.5 rounded-pill bg-fits-tint px-3 text-caption font-semibold text-success-text"
                      >
                        <Play size={12} aria-hidden filled />

                        {t("Active")}
                      </span>
                    ) : null}
                  </Pressable>
                </li>
              );
            })}
          </ul>
          {more ? (
            <PagedFooter
              hasMore={more.hasMore}
              loading={more.loadingMore}
              failed={more.loadMoreFailed}
              onLoadMore={more.loadMore}
              count={sessions.length}
              skeleton={
                <ul
                  aria-hidden
                  data-testid="history-footer-skeleton"
                  className="flex flex-col gap-4 py-3"
                >
                  {[0, 1].map((i) => (
                    <li key={i} className="flex items-center gap-4">
                      <span className="size-[52px] shrink-0 rounded-card bg-border/50" />
                      <span className="flex flex-col gap-2">
                        <span className="h-3 w-40 rounded-card bg-border/50" />
                        <span className="h-3 w-24 rounded-card bg-border/50" />
                      </span>
                    </li>
                  ))}
                </ul>
              }
              testId="history-footer"
            />
          ) : null}
          {selected && onCorrect ? (
            <HistoryValues
              session={selected}
              system={system}
              template={template}
              onCorrect={onCorrect}
            />
          ) : null}
          {selected ? (
            <div className="flex flex-wrap items-center gap-1 pt-2">
              <Pressable
                type="button"
                onClick={() => onDelete(selected)}
                data-testid="history-delete"
                className={clsx(LINK_ROW, "text-error")}
              >
                <Trash2 size={20} aria-hidden />

                {t("Delete This Session")}
              </Pressable>
              <span className="grow" />
              <Pressable
                type="button"
                onClick={() => onExport(selected, "csv")}
                className={clsx(LINK_ROW, "text-link")}
              >
                {t("Export CSV")}
              </Pressable>
              <Pressable
                type="button"
                onClick={() => onExport(selected, "pdf")}
                className={clsx(LINK_ROW, "text-link")}
              >
                {t("Export PDF")}
              </Pressable>
            </div>
          ) : null}
        </div>
      )}
    </Sheet>
  );
}

const MONTHS = [
  "Jan",
  "Feb",
  "Mar",
  "Apr",
  "May",
  "Jun",
  "Jul",
  "Aug",
  "Sep",
  "Oct",
  "Nov",
  "Dec",
];

/** "Nov 22, 2026": the UTC date the session was taken. */
export function formatSessionDate(iso: string): string {
  const d = new Date(iso);
  return `${MONTHS[d.getUTCMonth()]} ${d.getUTCDate()}, ${d.getUTCFullYear()}`;
}
