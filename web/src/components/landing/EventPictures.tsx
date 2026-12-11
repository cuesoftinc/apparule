"use client";

import { Pressable } from "@/components/ui/Pressable";
import { useCallback, useEffect, useRef, useState } from "react";
import { createPortal } from "react-dom";
import clsx from "clsx";
import { CONTROL, INK, ty } from "./landing-type";
import {
  EVENT_PICTURES,
  eventPicture,
  eventPictureFull,
  type RunwayEvent,
} from "./runway-events";
import { RUNWAY_PLACEHOLDERS } from "./runway-placeholders";

// A show's four pictures (the runway, front row, photographers' pit, backstage)
// as a strip of small thumbnails under its caption: four small squares on
// phones, small 3:2 pictures from 744. A tap opens them full screen over the
// page with Previous and Next, a counter and Close; Escape closes, the arrow
// keys step, Tab stays inside, and focus returns to the thumbnail that opened it.

const ARROW = "M15 5l-7 7 7 7";
const CLOSE = "M6 6l12 12M18 6L6 18";

function Glyph({ d }: { d: string }) {
  return (
    <svg
      viewBox="0 0 24 24"
      width="24"
      height="24"
      fill="none"
      stroke="currentColor"
      strokeWidth="2"
      strokeLinecap="round"
      strokeLinejoin="round"
      aria-hidden="true"
    >
      <path d={d} />
    </svg>
  );
}

const ROUND =
  "flex size-11 items-center justify-center rounded-full bg-white/15 text-ln-on-media hover:bg-white/30 active:bg-white/40";

function Viewer({
  event,
  start,
  onClose,
}: {
  event: RunwayEvent;
  start: number;
  onClose(): void;
}) {
  const [index, setIndex] = useState(start);
  const total = EVENT_PICTURES.length;
  const panel = useRef<HTMLDivElement>(null);
  const closeButton = useRef<HTMLButtonElement>(null);
  const step = useCallback(
    (by: number) => setIndex((i) => (i + by + total) % total),
    [total],
  );

  useEffect(() => {
    const previous = document.activeElement as HTMLElement | null;
    const overflow = document.documentElement.style.overflow;
    document.documentElement.style.overflow = "hidden";
    closeButton.current?.focus();
    const onKey = (e: KeyboardEvent) => {
      if (e.key === "Escape") onClose();
      else if (e.key === "ArrowLeft") step(-1);
      else if (e.key === "ArrowRight") step(1);
      else if (e.key === "Tab") {
        const items = panel.current?.querySelectorAll<HTMLElement>("button");
        if (!items?.length) return;
        const first = items[0];
        const last = items[items.length - 1];
        if (e.shiftKey && document.activeElement === first) {
          e.preventDefault();
          last.focus();
        } else if (!e.shiftKey && document.activeElement === last) {
          e.preventDefault();
          first.focus();
        }
      }
    };
    document.addEventListener("keydown", onKey);
    return () => {
      document.removeEventListener("keydown", onKey);
      document.documentElement.style.overflow = overflow;
      previous?.focus();
    };
  }, [onClose, step]);

  const picture = EVENT_PICTURES[index];
  return createPortal(
    <div
      ref={panel}
      role="dialog"
      aria-modal="true"
      aria-label={`${event.name}, pictures`}
      data-picture-viewer=""
      className="fixed inset-0 z-[100] flex flex-col items-center justify-center bg-black/95 p-4 font-ln-body"
      onClick={(e) => {
        if (e.target === e.currentTarget) onClose();
      }}
    >
      <Pressable
        ref={closeButton}
        type="button"
        aria-label="Close"
        onClick={onClose}
        className={clsx(ROUND, CONTROL, "absolute end-4 top-4")}
      >
        <Glyph d={CLOSE} />
      </Pressable>
      <img
        src={eventPictureFull(event.art, picture.kind)}
        width={1600}
        height={1067}
        alt={`${picture.label}, a generated picture for ${event.name}`}
        draggable={false}
        data-picture-full=""
        className="max-h-[70svh] w-full max-w-[min(100%,960px)] rounded-xl object-contain"
      />
      <p className={clsx(ty("body", INK.onMedia), "m-0 mt-4 text-center")}>
        {event.name} · {picture.label}
      </p>
      <div className="mt-3 flex items-center gap-4">
        <Pressable
          type="button"
          aria-label="Previous picture"
          onClick={() => step(-1)}
          className={clsx(ROUND, CONTROL)}
        >
          <Glyph d={ARROW} />
        </Pressable>
        <span
          data-picture-count=""
          className={clsx(ty("label", INK.onMedia), "tabular-nums")}
        >
          {index + 1} / {total}
        </span>
        <Pressable
          type="button"
          aria-label="Next picture"
          onClick={() => step(1)}
          className={clsx(ROUND, CONTROL, "[&>svg]:rotate-180")}
        >
          <Glyph d={ARROW} />
        </Pressable>
      </div>
    </div>,
    // inside the landing's own root, where its colour and type tokens are defined
    document.querySelector(".landing") ?? document.body,
  );
}

/** The strip: four small pictures; one tap opens them full screen at that picture. */
export function EventPictures({
  event,
  className,
  eager = false,
}: {
  event: RunwayEvent;
  className?: string;
  /** Fetch the thumbnails now (the show is on screen or next to it) instead of when they near the window. */
  eager?: boolean;
}) {
  const [open, setOpen] = useState<number | null>(null);
  const close = useCallback(() => setOpen(null), []);
  return (
    <>
      <ul
        data-picture-strip=""
        aria-label={`${event.name}, around the venue`}
        className={clsx("m-0 flex list-none items-center gap-2 p-0", className)}
      >
        {EVENT_PICTURES.map((picture, i) => (
          <li key={picture.kind} className="m-0">
            <Pressable
              type="button"
              aria-label={`Open ${picture.label}, ${event.name}`}
              aria-haspopup="dialog"
              onClick={() => setOpen(i)}
              className={clsx(
                "block size-11 overflow-hidden rounded-lg border border-white/60 bg-black/40 p-0 hover:border-white active:bg-black/70 active:opacity-80 min-[744px]:h-11 min-[744px]:w-16",
                CONTROL,
              )}
            >
              <img
                src={eventPicture(event.art, picture.kind)}
                width={600}
                height={400}
                alt=""
                loading={eager ? "eager" : "lazy"}
                style={{
                  backgroundColor: RUNWAY_PLACEHOLDERS[event.art]?.tone,
                }}
                decoding="async"
                draggable={false}
                className="block size-full object-cover"
              />
            </Pressable>
          </li>
        ))}
      </ul>
      {open !== null ? (
        <Viewer event={event} start={open} onClose={close} />
      ) : null}
    </>
  );
}
