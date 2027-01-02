"use client";

// Left column of the vault (Figma file A, Web pages 07 "Your 3D Body"): from
// 744 a left-aligned section title (the page header carries the title and
// no back arrow, the rail opens the vault), the summary card with Retake, the 3D preview with its measurement callouts and
// Front, Side and Back views, and the Height, Shoulder and Trouser Length
// figures. Height opens Edit Height.
import { SectionHead } from "@/components/ui/SectionHead";
import { Pressable } from "@/components/ui/Pressable";
import { IconButton } from "@/components/ui/IconButton";
import { Camera } from "@/components/icons";
import { Chip } from "@/components/ui/Chip";
import { ButtonGroup } from "@/components/ui/ButtonGroup";
import clsx from "clsx";
import { useState, type ReactNode } from "react";
import { Body3D } from "@/components/body-viewer/Body3D";
import { PORTRAIT_CONSENT_COPY } from "@/components/dashboard/try-on/TryOnPhotoDialogs";
import {
  TryOnPhoto,
  type PhotoCopy,
} from "@/components/dashboard/try-on/TryOnPhoto";
import { Tabs } from "@/components/ui/Tabs";
import { useMeasurePortrait } from "@/controllers/use-measure-portrait";
import type { UnitSystem } from "@/lib/height";
import { formatHeight } from "@/lib/height";
import type { Freshness, MeasurementTemplate } from "@/models";
import { Avatar, freshnessRing } from "@/components/ui/Avatar";
import { LessCertainDot } from "@/components/ui/AccuracyDisclaimer";
import { valueText } from "./vault-data";
import { useT } from "@/i18n/I18nProvider";
import { N_, tNow } from "@/i18n/marker";

type View = "front" | "side" | "back";
const VIEWS: View[] = ["front", "side", "back"];
const VIEW_LABEL: Record<View, string> = {
  front: N_("Front"),
  side: N_("Side"),
  back: N_("Back"),
};

/** The Measure tab's portrait (R60): the Try On picture's words, said for a portrait. */
export const PORTRAIT_COPY: PhotoCopy = {
  alt: N_("You, from your front photo"),
  note: N_(
    "This picture is generated. Your measurements come from your photos, not from it.",
  ),
  deletedBody: N_("Your portrait is gone."),
  consentTitle: N_("Use Your Photo for Your Portrait"),
  consentBody: PORTRAIT_CONSENT_COPY,
  deleteBody: N_(
    "Your portrait is removed from our servers. You can make a new one any time.",
  ),
};

export interface BodyFigures {
  /** name to cm, the values of the list beside the panel; the body itself can come from another set. */
  valuesCm: Record<string, number>;
  /** The names among them that are less certain; the list beside the panel says what the dot means. */
  lessCertain?: string[];
  heightCm: number | null;
  photoCount: number | null;
  /** Typed with a tape, not photographed: the photo count is left out. */
  fromTape?: boolean;
}

export interface BodyPanelProps {
  accountName: string;
  avatarSrc: string | null;
  freshness: Freshness | null;
  measuredLabel: string;
  built: BodyFigures | null;
  /** The list beside the panel: it names the first figure Bust or Chest. */
  template: MeasurementTemplate;
  system: UnitSystem;
  onRetake: () => void;
  onEditHeight: () => void;
  /** Change it to read the 3D body again (after a retake or a correction). */
  refreshKey?: string | number;
  /** The summary card's action; Measure Again on the Measure tab. */
  retakeLabel?: string;
  /** The Measure tab's own 3D body, on every width; replaces the preview card. */
  previewSlot?: ReactNode;
  /** Secondary actions beside the primary, in one row (outline Buttons, then MoreMenu). */
  actions?: ReactNode;
  /** R60: a photo-realistic portrait first, the 3D body one tap away. */
  portrait?: boolean;
}

// The preview card spans its column at every width from 744; the Height,
// Shoulder and Trouser Length stats are one row of three (BodyStats), under
// the Measure tab's body and inside the vault's card.
export const PREVIEW_ROW = "hidden flex-col gap-4 md:flex";
export const STATS_GRID = "grid grid-cols-3 gap-2";

/** Anatomical rows of the figure: Bust and Hips where they sit, Waist halfway, so the three read evenly spaced. */
const CALLOUT_TOPS = [54, 125, 196] as const;

function BodyStats({
  built,
  system,
  onEditHeight,
  className,
}: {
  built: BodyFigures | null;
  system: UnitSystem;
  onEditHeight: () => void;
  className?: string;
}) {
  const t = useT();
  const values = built?.valuesCm ?? {};
  const dot = (name: string) =>
    built?.lessCertain?.includes(name) ? <LessCertainDot /> : null;
  return (
    <div data-testid="body-stats" className={clsx(STATS_GRID, className)}>
      <Pressable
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
        <span className="block text-caption text-text-2">{t("Height")}</span>
        <span className="block text-body-lg font-bold text-text">
          {built?.heightCm ? formatHeight(built.heightCm, system) : "—"}
        </span>
      </Pressable>
      <div>
        <span className="block text-caption text-text-2">{t("Shoulder")}</span>
        <span className="flex gap-2 text-body-lg font-bold text-text">
          {valueText(values.shoulder, system)}
          {dot("shoulder")}
        </span>
      </div>
      <div>
        <span className="block text-caption text-text-2">
          {t("Trouser length")}
        </span>
        <span className="flex gap-2 text-body-lg font-bold text-text">
          {valueText(values.trouser_length, system)}
          {dot("trouser_length")}
        </span>
      </div>
    </div>
  );
}

export function BodyPanel({
  accountName,
  avatarSrc,
  freshness,
  measuredLabel,
  built,
  template,
  system,
  onRetake,
  onEditHeight,
  refreshKey,
  retakeLabel = N_("Retake"),
  previewSlot,
  portrait = false,
  actions,
}: BodyPanelProps) {
  const t = useT();
  const [view, setView] = useState<View>("front");
  const [tab, setTab] = useState<"first" | "second">("first");
  const picture = useMeasurePortrait(portrait, tab === "first");
  // No front photo, or no pictures made here: the panel is the 3D body alone.
  const tabbed =
    portrait &&
    picture.state.kind !== "off" &&
    picture.state.kind !== "no_person";
  const photoShown = tabbed && tab === "first";
  // A message in place of the picture is a compact card; the picture's own box keeps its height.
  const pictureBox = ["idle", "rendering", "ready"].includes(
    picture.state.kind,
  );
  const tabs = (
    <div data-slot="tabs">
      <Tabs labels={["Photo", "3D"]} active={tab} onChange={setTab} />
    </div>
  );
  const photo = (box: string, image: string, foot: string) => (
    <TryOnPhoto
      state={picture.state}
      copy={PORTRAIT_COPY}
      boxClassName={box}
      imageClassName={image}
      footClassName={foot}
      onRetry={picture.retry}
      onAllow={picture.allow}
      onNotNow={picture.decline}
      onDelete={picture.remove}
      onChooseBody={picture.chooseBody}
    />
  );
  const values = built?.valuesCm ?? {};
  const bustName = template === "men" ? "chest" : "bust";
  const callouts = [
    {
      label: bustName === "bust" ? tNow("Bust") : tNow("Chest"),
      name: bustName,
      top: CALLOUT_TOPS[0],
    },
    {
      label: N_("Waist"),
      name: "waist",
      top: CALLOUT_TOPS[1],
    },
    { label: N_("Hips"), name: "hip", top: CALLOUT_TOPS[2] },
  ];

  return (
    <section
      aria-label={t("Your 3D body")}
      className="flex min-w-0 flex-col gap-3"
      data-testid="body-panel"
    >
      {/* 16 to the card, as the Measurements column's title to its banner,
          so both columns start on one line. */}
      <SectionHead
        variant="title"
        className="hidden md:mb-1 md:flex"
        title={t("Your 3D Body")}
      />

      <div data-summary-card="" className="flex items-center gap-3">
        <Avatar
          size={32}
          name={accountName}
          src={avatarSrc}
          ring={freshnessRing(freshness)}
        />
        <div className="flex min-w-0 flex-1 flex-col">
          <span className="truncate text-caption text-text-2">
            <span>{measuredLabel}</span>
            {built?.fromTape ? null : (
              <>
                {" "}
                ·{" "}
                <span className="md:hidden">
                  {t("From Your")} {built?.photoCount ?? 2} {t("Photos")}
                </span>
                <span className="hidden md:inline">
                  {t("Built from Your")} {built?.photoCount ?? 2} {t("Photos")}
                </span>
              </>
            )}
          </span>
        </div>
      </div>
      <ButtonGroup>
        <IconButton
          onClick={onRetake}
          data-testid="vault-retake"
          aria-label={retakeLabel}
          tone="raised"
        >
          <Camera size={24} aria-hidden />
        </IconButton>
        {actions}
      </ButtonGroup>

      {previewSlot ? (
        <div data-testid="body-slot">
          {tabbed ? (
            <div className="flex flex-col gap-4">
              {tabs}
              <div
                data-slot="panel"
                role="tabpanel"
                aria-label={photoShown ? tNow("Photo") : "3D"}
              >
                {photoShown
                  ? photo(
                      pictureBox ? "h-[min(62svh,480px)] w-full" : "w-full",
                      "bg-bg-elev object-contain",
                      "min-h-[84px]",
                    )
                  : previewSlot}
              </div>
            </div>
          ) : (
            previewSlot
          )}
        </div>
      ) : null}

      <div data-preview-row="" className={PREVIEW_ROW}>
        {previewSlot ? null : (
          <div className="relative mt-6 w-full rounded-3xl border border-border bg-bg-elev p-3.5 pb-2">
            {photoShown ? null : (
              <span className="absolute end-3.5 top-3.5 z-10 inline-flex h-7 items-center rounded-pill bg-border/40 px-3 text-caption font-semibold text-text-2">
                {tNow("3D Preview")}
              </span>
            )}
            {tabbed ? <div className="mt-8">{tabs}</div> : null}
            <div
              className={clsx(
                "relative grid grid-cols-[200px_minmax(0,152px)] justify-center gap-3",
                tabbed ? "mt-4" : "mt-8",
              )}
            >
              {photoShown ? (
                <div
                  data-slot="panel"
                  role="tabpanel"
                  aria-label={tNow("Photo")}
                >
                  {photo(
                    "relative aspect-[200/327] w-full",
                    "bg-bg-elev object-contain",
                    "mt-3",
                  )}
                </div>
              ) : (
                <div
                  className="relative aspect-[200/327]"
                  data-testid="body-3d"
                >
                  <Body3D
                    view={view}
                    controls={false}
                    stageClassName="h-full"
                    className="size-full [&>div]:h-full"
                    refreshKey={refreshKey}
                    onMeasure={onRetake}
                  />
                </div>
              )}
              <div className="relative">
                {callouts.map((c) => (
                  <div
                    key={c.label}
                    className="absolute start-1 flex flex-col"
                    style={{ top: c.top }}
                  >
                    <span className="text-micro text-text-2">{c.label}</span>
                    <span className="flex gap-2 text-title font-bold leading-6 text-text">
                      {valueText(values[c.name], system)}
                      {built?.lessCertain?.includes(c.name) ? (
                        <LessCertainDot />
                      ) : null}
                    </span>
                  </div>
                ))}
              </div>
            </div>
            {photoShown ? null : (
              <div
                role="group"
                aria-label={tNow("Body view")}
                className="mt-4 flex justify-center gap-1"
              >
                {VIEWS.map((v) => (
                  <Chip
                    key={v}
                    label={VIEW_LABEL[v]}
                    kind={view === v ? "selected" : "default"}
                    onClick={() => setView(v)}
                  />
                ))}
              </div>
            )}
            <BodyStats
              built={built}
              system={system}
              onEditHeight={onEditHeight}
              className="mt-4 border-t border-border px-1 pt-4"
            />
          </div>
        )}

        {previewSlot ? (
          <BodyStats
            built={built}
            system={system}
            onEditHeight={onEditHeight}
            className="pt-1"
          />
        ) : null}
      </div>
    </section>
  );
}
