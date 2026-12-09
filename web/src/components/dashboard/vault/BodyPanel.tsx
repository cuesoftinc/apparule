"use client";

// Left column of the vault (Figma file A, Web pages 07 "Your 3D Body"): from
// 744 a left-aligned section title (the page header carries the title and
// no back arrow, the rail opens the vault), the summary card with Retake, the 3D preview with its measurement callouts and
// Front, Side and Back views, and the Height, Shoulder and Trouser Length
// figures. Height opens Edit Height.
import clsx from "clsx";
import { User } from "lucide-react";
import { SectionTitle } from "@/components/dashboard/page-scaffold";
import { useState, type ReactNode } from "react";
import { env } from "@/config/env";
import type { UnitSystem } from "@/lib/height";
import { formatHeight } from "@/lib/height";
import type { Freshness } from "@/models";
import { Avatar, freshnessRing } from "@/components/ui/Avatar";
import { valueText } from "./vault-data";

type View = "front" | "side" | "back";
const VIEWS: View[] = ["front", "side", "back"];
const VIEW_LABEL: Record<View, string> = {
  front: "Front",
  side: "Side",
  back: "Back",
};

const src = (view: View) => `/demo/body-render-${view}.jpg`;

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
  /** The summary card's action; Measure Again on the Measure tab. */
  retakeLabel?: string;
  /** The Measure tab's slot for the person's own 3D body; replaces the preview card. */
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
  retakeLabel = "Retake",
  previewSlot,
}: BodyPanelProps) {
  const [view, setView] = useState<View>("front");
  const values = built?.valuesCm ?? {};
  const bustName = values.bust !== undefined ? "bust" : "chest";
  const callouts = [
    {
      label: bustName === "bust" ? "Bust" : "Chest",
      cm: values[bustName],
      top: 54,
    },
    { label: "Waist", cm: values.waist, top: 151 },
    { label: "Hips", cm: values.hip, top: 195 },
  ];
  const others = VIEWS.filter((v) => v !== view);

  return (
    <section
      aria-label="Your 3D body"
      className="flex min-w-0 flex-col gap-2"
      data-testid="body-panel"
    >
      {/* 16 to the card, as the Measurements column's title to its banner,
          so both columns start on one line. */}
      <SectionTitle className="hidden md:mb-2 md:flex">
        Your 3D Body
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
            Your Measurements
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
          From Your {built?.photoCount ?? 2} Photos
        </span>
        <span className="hidden md:inline">
          Built from Your {built?.photoCount ?? 2} Photos
        </span>
      </p>

      <div data-preview-row="" className={PREVIEW_ROW}>
        {previewSlot ?? (
          <div className="relative mt-6 w-full rounded-[24px] border border-border bg-bg-elev p-3.5 pb-2">
            <span className="absolute right-3.5 top-3.5 z-10 inline-flex h-7 items-center rounded-pill bg-border/40 px-3 text-caption font-semibold text-text-2">
              3D Preview
            </span>
            <div className="relative mt-8 grid grid-cols-[200px_minmax(0,1fr)] gap-3">
              <div className="relative aspect-[200/327]">
                <div className="size-full overflow-hidden rounded-[16px] bg-border/40">
                  {env.testMode ? (
                    // eslint-disable-next-line @next/next/no-img-element -- static render fixture
                    <img
                      src={src(view)}
                      alt={`${VIEW_LABEL[view]} view of your 3D body`}
                      className="size-full object-cover"
                    />
                  ) : (
                    <div className="grid size-full place-items-center text-text-2">
                      <User size={48} aria-hidden />
                    </div>
                  )}
                </div>
                <svg
                  aria-hidden
                  viewBox="0 0 200 327"
                  className="pointer-events-none absolute inset-0 size-full overflow-visible text-accent-start"
                  fill="none"
                  stroke="currentColor"
                  strokeWidth="1"
                >
                  <polyline points="110,69 214,69" />
                  <polyline points="77,138 139,138 139,167 214,167" />
                  <polyline points="70,174 142,174 142,212 214,212" />
                </svg>
              </div>
              <div className="relative">
                {callouts.map((c) => (
                  <div
                    key={c.label}
                    className="absolute left-1 flex flex-col"
                    style={{ top: c.top }}
                  >
                    <span className="text-micro text-text-2">{c.label}</span>
                    <span className="text-title font-bold leading-6 text-text">
                      {valueText(c.cm, system)}
                    </span>
                  </div>
                ))}
                <div className="absolute bottom-0 left-1 flex gap-2">
                  {others.map((v) => (
                    <button
                      key={v}
                      type="button"
                      aria-label={`${VIEW_LABEL[v]} view`}
                      onClick={() => setView(v)}
                      className="flex cursor-pointer flex-col items-center gap-1 text-micro text-text-2 transition-opacity duration-120 ease-standard hover:opacity-80 active:opacity-60 motion-reduce:transition-none"
                    >
                      <span className="grid h-[68px] w-12 place-items-center overflow-hidden rounded-card bg-border/40">
                        {env.testMode ? (
                          // eslint-disable-next-line @next/next/no-img-element -- static render fixture
                          <img
                            src={src(v)}
                            alt=""
                            className="size-full object-cover"
                          />
                        ) : null}
                      </span>
                      {VIEW_LABEL[v]}
                    </button>
                  ))}
                </div>
              </div>
            </div>
            <div
              role="group"
              aria-label="Body view"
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
            aria-label={`Height ${built?.heightCm ? formatHeight(built.heightCm, system) : "not set"}, edit`}
            className="-mx-1 cursor-pointer rounded-card px-1 text-left transition-colors duration-120 ease-standard hover:bg-border/30 active:bg-border/50 motion-reduce:transition-none"
          >
            <span className="block text-caption text-text-2">Height</span>
            <span className="block text-body-lg font-bold text-text">
              {built?.heightCm ? formatHeight(built.heightCm, system) : "—"}
            </span>
          </button>
          <div>
            <span className="block text-caption text-text-2">Shoulder</span>
            <span className="block text-body-lg font-bold text-text">
              {valueText(values.shoulder, system)}
            </span>
          </div>
          <div>
            <span className="block text-caption text-text-2">
              Trouser length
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
