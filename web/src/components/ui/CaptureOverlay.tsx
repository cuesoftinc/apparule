"use client";

// CaptureOverlay — design.md §8.2b: guide searching (silhouette pulses
// gently) / aligned (guide turns success) / countdown / qc-hint (chip slot)
// — dashed silhouette vector over the camera viewport (MI-12).
// On-media capture UI: raw white over the camera feed is the documented
// token exception (web-implementation.md §3 note).
import type { ReactNode } from "react";
import clsx from "clsx";
import { CountdownRing } from "./CountdownRing";
import { QCHintChip, type QcFailCode } from "./QCHintChip";
import { useT } from "@/i18n/I18nProvider";
import {
  CAPTURE_OUTLINE_HEIGHT,
  CAPTURE_OUTLINE_TOP,
  CAPTURE_OUTLINES,
  type CaptureBody,
  type CapturePose,
} from "./captureOutlines";

const VIEWPORT = [360, 640] as const;

/** The SVG transform that puts a traced outline on the guide rectangle of the 360 x 640 viewport. */
/** An SVG transform attribute from its functions and their arguments. */
function svgTransform(fns: string[][]): string {
  return fns.map(([name, ...args]) => `${name}(${args.join(" ")})`).join(" ");
}

export function outlinePlacement(box: readonly [number, number]): string {
  const [vw, vh] = VIEWPORT;
  const wanted = vh * CAPTURE_OUTLINE_HEIGHT;
  const height = Math.min(wanted, (0.9 * vw * box[1]) / box[0]);
  const scale = height / box[1];
  const x = (vw - box[0] * scale) / 2;
  const y = vh * CAPTURE_OUTLINE_TOP + (wanted - height) / 2;
  return svgTransform([
    ["translate", x.toFixed(2), y.toFixed(2)],
    ["scale", scale.toFixed(5)],
  ]);
}

export type CaptureGuideState =
  "searching" | "aligned" | "countdown" | "qc-hint";

export interface CaptureOverlayProps {
  guide: CaptureGuideState;
  /** countdown guide: the current tick. */
  countdownValue?: 1 | 2 | 3;
  /** qc-hint guide: the fail code to surface. */
  qcCode?: QcFailCode;
  /** Whose silhouette the guide traces: the person's body choice. */
  body?: CaptureBody;
  /** Front or right-side outline. */
  pose?: CapturePose;
  /** The camera viewport (video / img); fills the frame behind the guide. */
  children?: ReactNode;
  className?: string;
}

export function CaptureOverlay({
  guide,
  countdownValue = 3,
  qcCode,
  body = "neutral",
  pose = "front",
  children,
  className,
}: CaptureOverlayProps) {
  const t = useT();
  const outline = CAPTURE_OUTLINES[body][pose];
  const placement = outlinePlacement(outline.box);
  return (
    <div
      data-guide={guide}
      className={clsx(
        // Figma master (63:701): 9:16 viewport, 40% scrim, corner marks,
        // top instruction line.
        "relative aspect-[9/16] w-full overflow-hidden rounded-card bg-black",
        className,
      )}
    >
      <div className="absolute inset-0">{children}</div>
      <div className="absolute inset-0 bg-black/40" aria-hidden />

      {/* viewfinder corner marks */}
      <svg
        data-testid="corner-marks"
        viewBox="0 0 360 640"
        aria-hidden="true"
        className="absolute inset-0 size-full"
        preserveAspectRatio="none"
      >
        <g fill="none" stroke="white" strokeWidth={3} strokeLinecap="round">
          <path d="M24 56 V32 H48 M312 32 H336 V56 M336 584 V608 H312 M48 608 H24 V584" />
        </g>
      </svg>

      {/* instruction line — 16px semibold white, centred in the band above the
          outline (the outline starts at CAPTURE_OUTLINE_TOP, 8% of the height)
          and between the corner marks, so it never touches the head. */}
      <div className="absolute inset-x-14 top-0 flex h-[7%] items-center justify-center">
        <p className="min-w-0 truncate text-center text-body-lg font-semibold text-white">
          {guide === "aligned"
            ? t("Perfect — hold still")
            : t("Stand inside the outline")}
        </p>
      </div>

      {/* The guide: the outline traced a constant gap outside the model of the
          person's body choice (head to feet), placed by the viewport's height
          fractions; dashed while searching, solid success stroke when aligned
          (MI-12). */}
      <svg
        data-testid="silhouette"
        viewBox={`0 0 ${VIEWPORT[0]} ${VIEWPORT[1]}`}
        aria-hidden="true"
        className={clsx(
          "absolute inset-0 size-full",
          guide === "searching" &&
            "animate-[silhouette-pulse_2s_ease-in-out_infinite] motion-reduce:animate-none motion-reduce:opacity-70",
          guide !== "searching" && "opacity-80",
        )}
      >
        <path
          d={outline.path}
          transform={placement}
          fill="none"
          stroke={guide === "aligned" ? "var(--ap-success)" : "white"}
          strokeWidth={2}
          strokeDasharray={guide === "aligned" ? undefined : "6 5"}
          strokeLinejoin="round"
          vectorEffect="non-scaling-stroke"
        />
      </svg>

      {guide === "countdown" ? (
        <div className="absolute inset-0 grid place-items-center">
          <CountdownRing value={countdownValue} />
        </div>
      ) : null}

      {guide === "qc-hint" && qcCode ? (
        <div className="absolute inset-x-0 bottom-6 flex justify-center px-4">
          <QCHintChip code={qcCode} />
        </div>
      ) : null}
    </div>
  );
}
