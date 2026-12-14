"use client";

// Trim Bar (Figma "Reel Creator · Details"): a filmstrip of the clip with a
// violet window between two handles, and Start, "n s selected" and End under
// it. Handles drag by pointer and move by arrow keys (a second, Shift a
// tenth of the clip).
import { Pressable } from "@/components/ui/Pressable";
import clsx from "clsx";
import { ChevronLeft, ChevronRight } from "@/components/icons";
import { useRef, type KeyboardEvent, type PointerEvent } from "react";
import type { Trim } from "@/lib/creator-limits";
import { formatClock } from "./CameraScreen";
import { useT } from "@/i18n/I18nProvider";

const STEP_MS = 1000;

export function TrimBar({
  clipMs,
  trim,
  frames,
  minMs,
  maxMs,
  onChange,
}: {
  clipMs: number;
  trim: Trim;
  frames: string[];
  minMs: number;
  maxMs: number;
  onChange: (trim: Trim) => void;
}) {
  const t = useT();
  const track = useRef<HTMLDivElement>(null);
  const left = (trim.startMs / clipMs) * 100;
  const right = (trim.endMs / clipMs) * 100;
  const keptSeconds = Math.round((trim.endMs - trim.startMs) / 1000);

  const move = (edge: "start" | "end", to: number) => {
    if (edge === "start") {
      const startMs = Math.min(
        Math.max(to, trim.endMs - maxMs, 0),
        trim.endMs - Math.min(minMs, clipMs),
      );
      onChange({ startMs: Math.round(startMs), endMs: trim.endMs });
    } else {
      const endMs = Math.max(
        Math.min(to, trim.startMs + maxMs, clipMs),
        trim.startMs + Math.min(minMs, clipMs),
      );
      onChange({ startMs: trim.startMs, endMs: Math.round(endMs) });
    }
  };

  const atPointer = (event: PointerEvent<HTMLButtonElement>) => {
    const box = track.current?.getBoundingClientRect();
    if (!box) return 0;
    const ratio = (event.clientX - box.left) / box.width;
    return Math.min(Math.max(ratio, 0), 1) * clipMs;
  };

  const handleKey =
    (edge: "start" | "end") => (event: KeyboardEvent<HTMLButtonElement>) => {
      const step = event.shiftKey ? clipMs / 10 : STEP_MS;
      const from = edge === "start" ? trim.startMs : trim.endMs;
      if (event.key === "ArrowLeft" || event.key === "ArrowDown") {
        event.preventDefault();
        move(edge, from - step);
      } else if (event.key === "ArrowRight" || event.key === "ArrowUp") {
        event.preventDefault();
        move(edge, from + step);
      } else if (event.key === "Home") {
        event.preventDefault();
        move(edge, 0);
      } else if (event.key === "End") {
        event.preventDefault();
        move(edge, clipMs);
      }
    };

  const handle = (edge: "start" | "end", at: number) => (
    <Pressable
      type="button"
      role="slider"
      aria-label={edge === "start" ? t("Trim start") : t("Trim end")}
      aria-orientation="horizontal"
      aria-valuemin={0}
      aria-valuemax={Math.round(clipMs / 1000)}
      aria-valuenow={Math.round(
        (edge === "start" ? trim.startMs : trim.endMs) / 1000,
      )}
      aria-valuetext={formatClock(edge === "start" ? trim.startMs : trim.endMs)}
      data-testid={`trim-${edge}`}
      onKeyDown={handleKey(edge)}
      onPointerDown={(event) =>
        event.currentTarget.setPointerCapture(event.pointerId)
      }
      onPointerMove={(event) => {
        if (event.currentTarget.hasPointerCapture(event.pointerId)) {
          move(edge, atPointer(event));
        }
      }}
      className={clsx(
        "absolute inset-y-0 z-10 grid w-3.5 cursor-ew-resize touch-none place-items-center bg-accent text-on-accent outline-none",
        "focus-visible:ring-2 focus-visible:ring-on-media",
        edge === "start" ? "rounded-s-lg" : "rounded-e-lg",
      )}
      style={{
        left: edge === "start" ? `${at}%` : undefined,
        right: edge === "end" ? `${100 - at}%` : undefined,
      }}
    >
      {edge === "start" ? (
        <ChevronLeft size={10} aria-hidden />
      ) : (
        <ChevronRight size={10} aria-hidden />
      )}
    </Pressable>
  );

  return (
    <div data-testid="trim-bar" className="flex flex-col gap-1.5">
      <div
        ref={track}
        className="relative h-[54px] overflow-hidden rounded-lg bg-immersive-card"
      >
        <div className="absolute inset-0 flex">
          {frames.map((url, index) => (
            // eslint-disable-next-line @next/next/no-img-element -- local blob frames
            <img
              data-image-size="local"
              key={index}
              src={url}
              alt=""
              className="h-full min-w-0 flex-1 object-cover"
            />
          ))}
        </div>
        <div
          aria-hidden
          className="absolute inset-y-0 start-0 bg-immersive-card/80"
          style={{ width: `${left}%` }}
        />
        <div
          aria-hidden
          className="absolute inset-y-0 end-0 bg-immersive-card/80"
          style={{ width: `${100 - right}%` }}
        />
        <div
          aria-hidden
          className="pointer-events-none absolute inset-y-0 border-y-[3px] border-accent"
          style={{ left: `${left}%`, right: `${100 - right}%` }}
        />
        {handle("start", left)}
        {handle("end", right)}
      </div>
      <div className="tnum grid grid-cols-3 text-micro text-text-2">
        <span>
          {t("Start")} {formatClock(trim.startMs)}
        </span>
        <span className="text-center font-semibold text-accent-text">
          {keptSeconds} {t("s selected")}
        </span>
        <span className="text-end">
          {t("End")} {formatClock(trim.endMs)}
        </span>
      </div>
    </div>
  );
}
