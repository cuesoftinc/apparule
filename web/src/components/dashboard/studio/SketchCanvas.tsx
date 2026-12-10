"use client";

// The sketch pad: a canvas drawn with pointer events (mouse, touch and pen).
// The parent owns the strokes; this part draws them and reports new ones.
import { useEffect, useRef } from "react";
import {
  SKETCH_HEIGHT,
  SKETCH_WIDTH,
  drawStrokes,
  toSketchPoint,
  type Stroke,
} from "./sketch-model";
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
    <canvas
      ref={canvas}
      width={SKETCH_WIDTH}
      height={SKETCH_HEIGHT}
      role="img"
      aria-label={tNow("Sketch pad")}
      data-testid="sketch-canvas"
      // none: the pad takes touch and pen drags, so the page does not scroll under them.
      style={{ touchAction: "none" }}
      className="aspect-[4/5] w-full cursor-crosshair rounded-card border border-border bg-white"
      onPointerDown={(event) => {
        if (disabled || pointer.current !== null) return;
        event.currentTarget.setPointerCapture?.(event.pointerId);
        pointer.current = event.pointerId;
        live.current = { colour, width, points: [point(event)] };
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
        if (done) onStroke(done);
      }}
      onPointerCancel={(event) => {
        if (pointer.current !== event.pointerId) return;
        pointer.current = null;
        live.current = null;
        paint();
      }}
    />
  );
}
