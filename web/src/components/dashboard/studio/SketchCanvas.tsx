"use client";

// The sketch pad: a canvas drawn with pointer events (mouse, touch and pen).
// The parent owns the strokes; this part draws them and reports new ones.
import { useEffect, useRef, useState } from "react";
import {
  SKETCH_COLOURS,
  SKETCH_HEIGHT,
  SKETCH_WIDTH,
  drawStrokes,
  toSketchPoint,
  type Stroke,
} from "./sketch-model";
import { useT } from "@/i18n/I18nProvider";
import { tNow } from "@/i18n/marker";

export function SketchCanvas({
  strokes,
  colour,
  width,
  onStroke,
  disabled = false,
}: {
  strokes: readonly Stroke[];
  colour: string;
  width: number;
  onStroke: (stroke: Stroke) => void;
  disabled?: boolean;
}) {
  const canvas = useRef<HTMLCanvasElement>(null);
  const live = useRef<Stroke | null>(null);
  const pointer = useRef<number | null>(null);
  const [drawing, setDrawing] = useState(false);
  const t = useT();

  const paint = () => {
    const ctx = canvas.current?.getContext("2d");
    if (!ctx) return;
    drawStrokes(ctx, live.current ? [...strokes, live.current] : strokes);
  };
  useEffect(paint);

  const point = (event: React.PointerEvent<HTMLCanvasElement>) =>
    toSketchPoint(
      event.clientX,
      event.clientY,
      event.currentTarget.getBoundingClientRect(),
    );

  return (
    <div className="relative w-full">
      <canvas
        ref={canvas}
        width={SKETCH_WIDTH}
        height={SKETCH_HEIGHT}
        role="img"
        aria-label={tNow("Sketch pad")}
        data-testid="sketch-canvas"
        // none: the pad takes touch and pen drags, so the page does not scroll under them.
        style={{ touchAction: "none" }}
        className="block aspect-[4/5] w-full cursor-crosshair border-y border-border bg-white md:rounded-card md:border"
        onPointerDown={(event) => {
          if (disabled || pointer.current !== null) return;
          event.currentTarget.setPointerCapture?.(event.pointerId);
          pointer.current = event.pointerId;
          live.current = { colour, width, points: [point(event)] };
          setDrawing(true);
          paint();
        }}
        onPointerMove={(event) => {
          if (pointer.current !== event.pointerId || !live.current) return;
          live.current.points.push(point(event));
          paint();
        }}
        onPointerUp={(event) => {
          if (pointer.current !== event.pointerId) return;
          const done = live.current;
          pointer.current = null;
          live.current = null;
          setDrawing(false);
          if (done) onStroke(done);
        }}
        onPointerCancel={(event) => {
          if (pointer.current !== event.pointerId) return;
          pointer.current = null;
          live.current = null;
          setDrawing(false);
          paint();
        }}
      />
      {strokes.length === 0 && !drawing ? (
        <p
          data-testid="sketch-hint"
          // The pad is white in both themes, so the hint takes the ink colour, not a theme text token.
          style={{ color: SKETCH_COLOURS[0] }}
          className="pointer-events-none absolute inset-0 grid place-items-center px-8 text-center font-display text-body-lg opacity-50"
        >
          {t("Draw here, or upload a sketch")}
        </p>
      ) : null}
    </div>
  );
}
