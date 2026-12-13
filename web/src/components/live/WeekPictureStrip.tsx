"use client";

// A fashion week's strip of show pictures under its caption (R55): the runway,
// front row, photographers' pit and backstage as thumbnails of one 3:4 shape.
// A click opens them full screen at the one clicked, over the page, with
// Previous and Next, a counter and Close; Escape closes, the arrow keys step.
// Only the slots the week has are drawn; none draws nothing.
import { Pressable } from "@/components/ui/Pressable";
import { useState } from "react";
import * as RadixDialog from "@radix-ui/react-dialog";
import clsx from "clsx";
import Image from "next/image";
import { ChevronLeft, ChevronRight, X } from "@/components/icons";
import type {
  FashionWeekPicture,
  FashionWeekPictureKind,
} from "@/models/entities/live";
import { useT } from "@/i18n/I18nProvider";
import { N_ } from "@/i18n/marker";

const KIND_LABEL: Record<FashionWeekPictureKind, string> = {
  runway: N_("The Runway"),
  front_row: N_("Front Row"),
  pit: N_("Photographers’ Pit"),
  backstage: N_("Backstage"),
};

const ROUND =
  "grid size-11 cursor-pointer place-items-center rounded-pill bg-on-media/15 text-on-media transition-colors duration-120 ease-standard hover:bg-on-media/30 active:bg-on-media/40 focus-visible:ring-2 focus-visible:ring-accent disabled:cursor-not-allowed disabled:opacity-40 motion-reduce:transition-none";

export function WeekPictureStrip({
  pictures,
  weekName,
  className,
}: {
  pictures: readonly FashionWeekPicture[] | undefined;
  weekName: string;
  className?: string;
}) {
  const t = useT();
  const [open, setOpen] = useState<number | null>(null);
  if (!pictures || pictures.length === 0) return null;
  const total = pictures.length;
  const current = open === null ? null : pictures[open];
  const step = (by: number) =>
    setOpen((i) => (i === null ? i : (i + by + total) % total));
  return (
    <>
      <ul
        aria-label={t("Show Pictures")}
        data-testid="week-picture-strip"
        className={clsx("mt-3 flex max-w-[420px] gap-2", className)}
      >
        {pictures.map((picture, i) => (
          <li key={picture.kind} className="min-w-0 flex-1">
            <Pressable
              type="button"
              aria-label={t(KIND_LABEL[picture.kind])}
              onClick={() => setOpen(i)}
              className="relative block aspect-[3/4] w-full cursor-pointer overflow-hidden rounded-card bg-raised outline-none transition-opacity duration-120 ease-standard hover:opacity-80 active:opacity-60 focus-visible:ring-2 focus-visible:ring-accent motion-reduce:transition-none"
            >
              <Image
                src={picture.url}
                alt=""
                fill
                sizes="(max-width: 743px) 25vw, 105px"
                className="object-cover"
              />
            </Pressable>
          </li>
        ))}
      </ul>
      <RadixDialog.Root
        open={current !== null && current !== undefined}
        onOpenChange={(next) => {
          if (!next) setOpen(null);
        }}
      >
        <RadixDialog.Portal>
          <RadixDialog.Content
            aria-describedby={undefined}
            data-testid="week-picture-viewer"
            onKeyDown={(e) => {
              if (e.key === "ArrowLeft") step(-1);
              else if (e.key === "ArrowRight") step(1);
            }}
            className="fixed inset-0 z-50 flex flex-col bg-immersive text-on-media outline-none"
          >
            <RadixDialog.Title className="sr-only">
              {current
                ? `${weekName}, ${t(KIND_LABEL[current.kind])}`
                : weekName}
            </RadixDialog.Title>
            <div className="flex items-center justify-between p-4">
              <RadixDialog.Close className={ROUND} aria-label={t("Close")}>
                <X size={24} aria-hidden />
              </RadixDialog.Close>
              <span className="tnum text-body text-on-media">
                {open !== null
                  ? t("{index} of {total}", { index: open + 1, total })
                  : null}
              </span>
              <span className="size-11" aria-hidden />
            </div>
            <div className="relative min-h-0 flex-1">
              {current ? (
                <Image
                  src={current.url}
                  alt={t(KIND_LABEL[current.kind])}
                  fill
                  sizes="100vw"
                  className="object-contain"
                />
              ) : null}
            </div>
            <div className="flex items-center justify-center gap-3 p-4">
              <Pressable
                type="button"
                aria-label={t("Previous Picture")}
                onClick={() => step(-1)}
                disabled={total < 2}
                className={ROUND}
              >
                <ChevronLeft size={24} aria-hidden className="rtl:rotate-180" />
              </Pressable>
              <span className="min-w-32 text-center text-body font-semibold">
                {current ? t(KIND_LABEL[current.kind]) : null}
              </span>
              <Pressable
                type="button"
                aria-label={t("Next Picture")}
                onClick={() => step(1)}
                disabled={total < 2}
                className={ROUND}
              >
                <ChevronRight
                  size={24}
                  aria-hidden
                  className="rtl:rotate-180"
                />
              </Pressable>
            </div>
          </RadixDialog.Content>
        </RadixDialog.Portal>
      </RadixDialog.Root>
    </>
  );
}
