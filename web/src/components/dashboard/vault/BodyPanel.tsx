"use client";

// Left column of the vault (Figma file A, Web pages 07 "Your 3D Body"): from
// 744 a left-aligned section title (the page header carries the title and
// no back arrow, the rail opens the vault), the summary card with Retake, the 3D preview with its measurement callouts and
// Front, Side and Back views, and the Height, Shoulder and Trouser Length
// figures. Height opens Edit Height.
import clsx from "clsx";
import { SectionTitle } from "@/components/dashboard/page-scaffold";
import { useState, type ReactNode } from "react";
import { Body3D } from "@/components/body-viewer/Body3D";
import type { UnitSystem } from "@/lib/height";
import { formatHeight } from "@/lib/height";
import type { Freshness } from "@/models";
import { Avatar, freshnessRing } from "@/components/ui/Avatar";
import { valueText } from "./vault-data";
import { useT } from "@/i18n/I18nProvider";
import { N_ } from "@/i18n/marker";
import { tNow } from "@/i18n/marker";

type View = "front" | "side" | "back";
const VIEWS: View[] = ["front", "side", "back"];
const VIEW_LABEL: Record<View, string> = {
  front: N_("Front"),
  side: N_("Side"),
  back: N_("Back"),
};

export interface BodyFigures {
  /** name to cm, from the session the preview was built from. */
  valuesCm: Record<string, number>;
  heightCm: number | null;
  photoCount: number | null;
}

export interface BodyPanelProps {
  accountName: string;
  avatarSrc: string | null;
  freshness: Freshness | null;
  measuredLabel: string;
  built: BodyFigures | null;
  system: UnitSystem;
  onRetake: () => void;
  onEditHeight: () => void;
  /** Change it to read the 3D body again (after a retake or a correction). */
  refreshKey?: string | number;
  /** The summary card's action; Measure Again on the Measure tab. */
  retakeLabel?: string;
  /** The Measure tab's own 3D body, on every width; replaces the preview card. */
  previewSlot?: ReactNode;
}

// From 900 the preview card spans its column with the figures under it; at
// 744 to 899, where the columns stack, the card keeps its drawing's width
// and the figures stand beside it, so no narrow card floats in a wide row.
export const PREVIEW_ROW =
  "hidden flex-col gap-4 md:flex md:max-[899px]:grid md:max-[899px]:grid-cols-[353px_minmax(0,1fr)] md:max-[899px]:items-start md:max-[899px]:gap-x-8";
export const FIGURES =
  "grid grid-cols-3 gap-2 md:max-[899px]:mt-6 md:max-[899px]:grid-cols-1 md:max-[899px]:gap-5";

const BUTTON_TEXT =
  "cursor-pointer text-body font-semibold text-accent-text transition-colors duration-120 ease-standard hover:underline active:opacity-70 motion-reduce:transition-none";

export function BodyPanel({
  accountName,
  avatarSrc,
  freshness,
  measuredLabel,
  built,
  system,
  onRetake,
  onEditHeight,
  refreshKey,
  retakeLabel = N_("Retake"),
  previewSlot,
}: BodyPanelProps) {
  const t = useT();
  const [view, setView] = useState<View>("front");
  const values = built?.valuesCm ?? {};
  const bustName = values.bust !== undefined ? "bust" : "chest";
  const callouts = [
    {
      label: bustName === "bust" ? tNow("Bust") : tNow("Chest"),
      cm: values[bustName],
      top: 54,
    },
    { label: N_("Waist"), cm: values.waist, top: 151 },
    { label: N_("Hips"), cm: values.hip, top: 195 },
  ];

  return (
    <section
      aria-label={t("Your 3D body")}
      className="flex min-w-0 flex-col gap-2"
      data-testid="body-panel"
    >
      {/* 16 to the card, as the Measurements column's title to its banner,
          so both columns start on one line. */}
      <SectionTitle className="hidden md:mb-2 md:flex">
        {t("Your 3D Body")}
      </SectionTitle>

      <div
        data-summary-card=""
        className="flex items-center gap-4 rounded-card border border-border bg-bg-elev p-4"
      >
        <Avatar
          size={44}
          name={accountName}
          src={avatarSrc}
          ring={freshnessRing(freshness)}
        />
        <div className="flex min-w-0 flex-1 flex-col">
          <span className="truncate text-body font-semibold text-text">
            {t("Your Measurements")}
          </span>
          <span className="text-caption text-text-2">{measuredLabel}</span>
        </div>
        <button
          type="button"
          onClick={onRetake}
          data-testid="vault-retake"
          className={BUTTON_TEXT}
        >
          {retakeLabel}
        </button>
      </div>
      <p className="text-caption text-text-2 max-md:mb-8">
        <span className="md:hidden">
          {t("From Your")} {built?.photoCount ?? 2} {t("Photos")}
        </span>
        <span className="hidden md:inline">
          {t("Built from Your")} {built?.photoCount ?? 2} {t("Photos")}
        </span>
      </p>

      {previewSlot ? (
        <div data-testid="body-slot" className="mt-2">
          {previewSlot}
        </div>
      ) : null}

      <div data-preview-row="" className={PREVIEW_ROW}>
        {previewSlot ? null : (
          <div className="relative mt-6 w-full rounded-[24px] border border-border bg-bg-elev p-3.5 pb-2">
            <span className="absolute end-3.5 top-3.5 z-10 inline-flex h-7 items-center rounded-pill bg-border/40 px-3 text-caption font-semibold text-text-2">
              {t("3D Preview")}
            </span>
            <div className="relative mt-8 grid grid-cols-[200px_minmax(0,1fr)] gap-3">
              <div className="relative aspect-[200/327]" data-testid="body-3d">
                <Body3D
                  view={view}
                  controls={false}
                  stageClassName="h-full"
                  className="size-full [&>div]:h-full"
                  refreshKey={refreshKey}
                  onMeasure={onRetake}
                />
              </div>
              <div className="relative">
                {callouts.map((c) => (
                  <div
                    key={c.label}
                    className="absolute start-1 flex flex-col"
                    style={{ top: c.top }}
                  >
                    <span className="text-micro text-text-2">{c.label}</span>
                    <span className="text-title font-bold leading-6 text-text">
                      {valueText(c.cm, system)}
                    </span>
                  </div>
                ))}
              </div>
            </div>
            <div
              role="group"
              aria-label={t("Body view")}
              className="mt-4 flex justify-center gap-1"
            >
              {VIEWS.map((v) => (
                <button
                  key={v}
                  type="button"
                  aria-pressed={view === v}
                  onClick={() => setView(v)}
                  className={clsx(
                    "h-9 min-w-14 cursor-pointer rounded-pill px-4 text-caption font-semibold transition-colors duration-120 ease-standard motion-reduce:transition-none",
                    view === v
                      ? "bg-accent-start/14 text-text"
                      : "text-text-2 hover:bg-border/40 active:bg-border/70",
                  )}
                >
                  {VIEW_LABEL[v]}
                </button>
              ))}
            </div>
          </div>
        )}

        <div className={FIGURES}>
          <button
            type="button"
            onClick={onEditHeight}
            data-testid="height-stat"
            aria-label={t("Height {value}, edit", {
              value: built?.heightCm
                ? formatHeight(built.heightCm, system)
                : t("not set"),
            })}
            className="-mx-1 cursor-pointer rounded-card px-1 text-start transition-colors duration-120 ease-standard hover:bg-border/30 active:bg-border/50 motion-reduce:transition-none"
          >
            <span className="block text-caption text-text-2">
              {t("Height")}
            </span>
            <span className="block text-body-lg font-bold text-text">
              {built?.heightCm ? formatHeight(built.heightCm, system) : "—"}
            </span>
          </button>
          <div>
            <span className="block text-caption text-text-2">
              {t("Shoulder")}
            </span>
            <span className="block text-body-lg font-bold text-text">
              {valueText(values.shoulder, system)}
            </span>
          </div>
          <div>
            <span className="block text-caption text-text-2">
              {t("Trouser length")}
            </span>
            <span className="block text-body-lg font-bold text-text">
              {valueText(values.trouser_length, system)}
            </span>
          </div>
        </div>
      </div>
    </section>
  );
}
