import type { SVGAttributes } from "react";
import clsx from "clsx";

// Glyphs of the landing: the Figma Icon master's own drawings (24 px box,
// 1.75 px stroke, round caps and joins). Each entry is the master's vectors
// with their offsets inside the box.
interface Part {
  x: number;
  y: number;
  d: string;
}

export const GLYPHS = {
  user: [
    {
      x: 4.5,
      y: 4,
      d: "M0 16C0 14.011 0.79 12.103 2.197 10.697C3.603 9.29 5.511 8.5 7.5 8.5C9.489 8.5 11.397 9.29 12.803 10.697C14.21 12.103 15 14.011 15 16M3.5 4C3.5 5.061 3.921 6.078 4.672 6.828C5.422 7.579 6.439 8 7.5 8C8.561 8 9.578 7.579 10.328 6.828C11.079 6.078 11.5 5.061 11.5 4C11.5 2.939 11.079 1.922 10.328 1.172C9.578 0.421 8.561 0 7.5 0C6.439 0 5.422 0.421 4.672 1.172C3.921 1.922 3.5 2.939 3.5 4Z",
    },
  ],
  check: [{ x: 5, y: 7.5, d: "M0 5L4.5 9.5L14 0" }],
  search: [
    {
      x: 4.5,
      y: 4.5,
      d: "M11.5 11.5L16 16M0 6.5C0 8.224 0.685 9.877 1.904 11.096C3.123 12.315 4.776 13 6.5 13C8.224 13 9.877 12.315 11.096 11.096C12.315 9.877 13 8.224 13 6.5C13 4.776 12.315 3.123 11.096 1.904C9.877 0.685 8.224 0 6.5 0C4.776 0 3.123 0.685 1.904 1.904C0.685 3.123 0 4.776 0 6.5Z",
    },
  ],
  shirt: [
    {
      x: 3,
      y: 4,
      d: "M5.5 0L0 3L2.5 7L5 6L5 16L13 16L13 6L15.5 7L18 3L12.5 0C12.5 0.928 12.131 1.818 11.475 2.475C10.818 3.131 9.928 3.5 9 3.5C8.072 3.5 7.182 3.131 6.525 2.475C5.869 1.818 5.5 0.928 5.5 0Z",
    },
  ],
  bag: [
    {
      x: 5,
      y: 4,
      d: "M4 4L4 3C4 2.204 4.316 1.441 4.879 0.879C5.441 0.316 6.204 0 7 0C7.796 0 8.559 0.316 9.121 0.879C9.684 1.441 10 2.204 10 3L10 4M0 4L14 4L13 16L1 16L0 4Z",
    },
  ],
  send: [{ x: 2, y: 2, d: "M20 0L13 20L9 11L0 7L20 0ZM20 0L9 11" }],
  pencil: [
    {
      x: 4,
      y: 3.879,
      d: "M0 16.121L1 12.121L12.5 0.621C12.898 0.223 13.437 0 14 0C14.563 0 15.102 0.223 15.5 0.621C15.898 1.019 16.121 1.559 16.121 2.121C16.121 2.684 15.898 3.223 15.5 3.621L4 15.121L0 16.121Z",
    },
  ],
  home: [{ x: 3, y: 4, d: "M0 7.5L9 0L18 7.5M2.5 6L2.5 16L15.5 16L15.5 6" }],
  // Save: the clothes hanger.
  hanger: [
    {
      x: 3.064,
      y: 2,
      d: "M8.936 6L17.336 12.2C17.561 12.376 17.726 12.617 17.81 12.891C17.894 13.164 17.892 13.456 17.805 13.728C17.718 14 17.55 14.239 17.323 14.413C17.096 14.587 16.821 14.687 16.536 14.7L1.336 14.7C1.05 14.687 0.776 14.587 0.549 14.413C0.322 14.239 0.154 14 0.067 13.728C-0.02 13.456 -0.022 13.164 0.062 12.891C0.146 12.617 0.311 12.376 0.536 12.2L8.936 6ZM8.936 6L8.936 4.6C9.391 4.6 9.835 4.465 10.214 4.212C10.592 3.96 10.887 3.6 11.061 3.18C11.235 2.76 11.28 2.297 11.192 1.851C11.103 1.405 10.884 0.995 10.562 0.674C10.241 0.352 9.831 0.133 9.385 0.044C8.938 -0.045 8.476 0.001 8.056 0.175C7.635 0.349 7.276 0.644 7.023 1.022C6.771 1.4 6.636 1.845 6.636 2.3",
    },
  ],
  heart: [
    {
      x: 5,
      y: 6.045,
      d: "M7 13.955C7 13.955 0 9.555 0 3.955C0.009 3.146 0.263 2.359 0.729 1.698C1.194 1.037 1.849 0.532 2.607 0.25C3.365 -0.031 4.191 -0.076 4.975 0.121C5.759 0.318 6.465 0.748 7 1.355C7.535 0.748 8.241 0.318 9.025 0.121C9.809 -0.076 10.635 -0.031 11.393 0.25C12.151 0.532 12.806 1.037 13.271 1.698C13.737 2.359 13.991 3.146 14 3.955C14 9.555 7 13.955 7 13.955Z",
    },
  ],
  comment: [
    {
      x: 4,
      y: 5,
      d: "M1 0L15 0C15.265 0 15.52 0.105 15.707 0.293C15.895 0.48 16 0.735 16 1L16 10C16 10.265 15.895 10.52 15.707 10.707C15.52 10.895 15.265 11 15 11L6 11L2 15L2 11L1 11C0.735 11 0.48 10.895 0.293 10.707C0.105 10.52 0 10.265 0 10L0 1C0 0.735 0.105 0.48 0.293 0.293C0.48 0.105 0.735 0 1 0Z",
    },
  ],
  share: [{ x: 4, y: 4, d: "M16 0L6 10M16 0L10 16L6 10M16 0L0 6L6 10" }],
  repost: [
    {
      x: 3,
      y: 2,
      d: "M14 0L18 4M18 4L14 8M18 4L3 4C2.204 4 1.441 4.316 0.879 4.879C0.316 5.441 0 6.204 0 7L0 9M4 20L0 16M0 16L4 12M0 16L15 16C15.796 16 16.559 15.684 17.121 15.121C17.684 14.559 18 13.796 18 13L18 11",
    },
  ],
  menu: [{ x: 4, y: 8, d: "M0 0L16 0M0 7L10 7" }],
  camera: [
    {
      x: 2,
      y: 4,
      d: "M12.5 0L7.5 0L5 3L2 3C1.47 3 0.961 3.211 0.586 3.586C0.211 3.961 0 4.47 0 5L0 14C0 14.53 0.211 15.039 0.586 15.414C0.961 15.789 1.47 16 2 16L18 16C18.53 16 19.039 15.789 19.414 15.414C19.789 15.039 20 14.53 20 14L20 5C20 4.47 19.789 3.961 19.414 3.586C19.039 3.211 18.53 3 18 3L15 3L12.5 0ZM13 9C13 10.657 11.657 12 10 12C8.343 12 7 10.657 7 9C7 7.343 8.343 6 10 6C11.657 6 13 7.343 13 9Z",
    },
  ],
  "credit-card": [
    {
      x: 4,
      y: 6,
      d: "M0 4L16 4M3 8.5L6 8.5M3 0L13 0C15 0 16 1 16 3L16 9C16 11 15 12 13 12L3 12C1 12 0 11 0 9L0 3C0 1 1 0 3 0Z",
    },
  ],
  "chevron-down": [{ x: 6, y: 9, d: "M0 0L6 6L12 0" }],
  "chevron-up": [{ x: 6, y: 9, d: "M0 6L6 0L12 6" }],
  // Device control glyphs; file A's Icon master takes them over (spec §1.7).
  play: [
    {
      x: 7,
      y: 5,
      d: "M0 1.065L0 12.935C0 13.754 0.921 14.265 1.637 13.856L11.663 7.922C12.38 7.512 12.38 6.489 11.663 6.08L1.637 0.144C0.921 -0.266 0 0.246 0 1.065Z",
    },
  ],
  pause: [{ x: 8.5, y: 6, d: "M0 0V12M7 0V12" }],
  replay: [{ x: 0, y: 0, d: "M4.5 12A7.5 7.5 0 1 0 6.7 6.7M6.7 3.1V6.7H10.3" }],
} as const satisfies Record<string, readonly Part[]>;

export type GlyphName = keyof typeof GLYPHS;

/** A Figma icon, drawn at its master's geometry: 24 px box, 1.75 px stroke. */
export function Glyph({
  name,
  size = 24,
  className,
  ...rest
}: {
  name: GlyphName;
  /** 24 (the master's size) or 20 (the device control). */
  size?: 20 | 24;
  className?: string;
} & Omit<SVGAttributes<SVGSVGElement>, "name" | "className">) {
  return (
    <svg
      viewBox="0 0 24 24"
      aria-hidden="true"
      fill="none"
      stroke="currentColor"
      strokeWidth="1.75"
      strokeLinecap="round"
      strokeLinejoin="round"
      data-glyph={name}
      className={clsx(
        size === 24 ? "size-6" : "size-5",
        "shrink-0 text-ln-text",
        className,
      )}
      {...rest}
    >
      {GLYPHS[name].map((part) => (
        <path
          key={part.d}
          d={part.d}
          transform={`translate(${part.x} ${part.y})`}
        />
      ))}
    </svg>
  );
}

/** The 14 px check of Badge and Check Row (Icon master set to 14 px). */
export function CheckMark({ className }: { className?: string }) {
  return (
    <svg
      viewBox="0 0 14 14"
      aria-hidden="true"
      fill="none"
      stroke="currentColor"
      strokeWidth="1.75"
      strokeLinecap="round"
      strokeLinejoin="round"
      data-glyph="check-14"
      className={clsx("size-3.5 shrink-0", className)}
    >
      <path
        d="M0 2.917L2.625 5.542L8.167 0"
        transform="translate(2.917 4.375)"
      />
    </svg>
  );
}

/** The 16 px pause glyph of the Motion Cue. */
export function PauseMark({ className }: { className?: string }) {
  return (
    <svg
      viewBox="0 0 16 16"
      aria-hidden="true"
      fill="none"
      stroke="currentColor"
      strokeWidth="1.75"
      strokeLinecap="round"
      strokeLinejoin="round"
      data-glyph="pause-16"
      className={clsx("size-4 shrink-0", className)}
    >
      <path d="M5.5 4V12M10.5 4V12" />
    </svg>
  );
}

/** The 16 px replay glyph of the Motion Cue. */
export function ReplayMark({ className }: { className?: string }) {
  return (
    <svg
      viewBox="0 0 16 16"
      aria-hidden="true"
      fill="none"
      stroke="currentColor"
      strokeWidth="1.75"
      strokeLinecap="round"
      strokeLinejoin="round"
      data-glyph="replay-16"
      className={clsx("size-4 shrink-0", className)}
    >
      <path d="M3 8A5 5 0 1 0 4.46 4.46M4.46 2.06V4.46H6.86" />
    </svg>
  );
}

/** The 16 px play glyph of the Motion Cue. */
export function PlayMark({ className }: { className?: string }) {
  return (
    <svg
      viewBox="0 0 16 16"
      aria-hidden="true"
      fill="none"
      stroke="currentColor"
      strokeWidth="1.75"
      strokeLinecap="round"
      strokeLinejoin="round"
      data-glyph="play-16"
      className={clsx("size-4 shrink-0", className)}
    >
      <path
        d="M0 0.71L0 8.623C0 9.169 0.614 9.51 1.091 9.237L7.775 5.281C8.253 5.008 8.253 4.326 7.775 4.053L1.091 0.096C0.614 -0.177 0 0.164 0 0.71Z"
        transform="translate(4.667 3.333)"
      />
    </svg>
  );
}
