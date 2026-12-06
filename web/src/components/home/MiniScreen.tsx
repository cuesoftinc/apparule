"use client";

// MiniScreen — scaled mini preview for the home page's walkthrough and
// deep-dive thumbs: real component instances composed at natural size and
// scaled down, exactly how the Figma thumbs are built (mobile screens at
// 0.4 of 390, dashboard screens at 0.42 of 1440 — canvas 195:2…/264:8…).
// Decorative: aria-hidden takes the mocks out of the a11y tree and the
// real `inert` attribute takes their focusable component instances out of
// the tab order (2026-07-21 audit: aria-hidden alone shipped 8 serious
// axe aria-hidden-focus — keyboard focus landed inside invisible mock UI).
// `fluid` previews
// downscale further to their container below the natural clip width
// (375-wide adaptation — Figma is a fixed 1440 canvas), in CSS alone: the
// height follows the clip's aspect ratio and the scale follows the container
// width (a container query unit), so the first paint is the final layout and
// nothing below a preview moves when scripts arrive.
import clsx from "clsx";
import type { CSSProperties, ReactNode } from "react";

export interface MiniScreenProps {
  /** Natural design size the children are composed at. */
  width: number;
  height: number;
  scale: number;
  /** Clip the scaled result to this box (defaults to width×height ×scale). */
  clipWidth?: number;
  clipHeight?: number;
  /** Shrink with the container when narrower than clipWidth. */
  fluid?: boolean;
  className?: string;
  children: ReactNode;
}

export function MiniScreen({
  width,
  height,
  scale,
  clipWidth,
  clipHeight,
  fluid = false,
  className,
  children,
}: MiniScreenProps) {
  const clipW = clipWidth ?? Math.round(width * scale);
  const clipH = clipHeight ?? Math.round(height * scale);

  const outer: CSSProperties = fluid
    ? { width: "100%", aspectRatio: `${clipW} / ${clipH}` }
    : { width: clipW, height: clipH };
  // tan(atan2(a, b)) is the unitless ratio a / b of two lengths.
  const factor = `min(1, tan(atan2(100cqw, ${clipW}px)))`;

  const screen = (
    <div
      aria-hidden
      inert
      data-testid="mini-screen"
      className={clsx(
        "pointer-events-none select-none overflow-hidden",
        className,
      )}
      style={outer}
    >
      <div
        style={{
          width,
          height,
          transform: fluid
            ? `scale(calc(${scale} * ${factor}))`
            : `scale(${scale})`,
          transformOrigin: "top left",
        }}
      >
        {children}
      </div>
    </div>
  );
  if (!fluid) return screen;
  return (
    <div
      data-testid="mini-screen-frame"
      style={{ width: "100%", maxWidth: clipW, containerType: "inline-size" }}
    >
      {screen}
    </div>
  );
}
