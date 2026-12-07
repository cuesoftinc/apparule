"use client";

import {
  useRef,
  type KeyboardEvent,
  type PointerEvent,
  type ReactNode,
} from "react";
import clsx from "clsx";
import { FOCUS } from "./landing-type";

// A snap row (spec C85 §1.6): items side by side that scroll sideways, each
// coming to rest on the page margin. It is not a control: the cursor stays
// default and nothing changes on hover; the region takes the focus ring, the
// arrow keys move one item, and a mouse drag or a touch swipe scrolls it.
// Its items carry their own widths; the row runs to the window edges so the
// next item peeks, with its first item on the margin.
export function SnapRow({
  label,
  children,
  className,
}: {
  /** The region's accessible name. */
  label: string;
  children: ReactNode;
  className?: string;
}) {
  const ref = useRef<HTMLDivElement>(null);
  const drag = useRef<{ x: number; left: number } | null>(null);

  const step = (direction: 1 | -1) => {
    const row = ref.current;
    const item = row?.firstElementChild as HTMLElement | null;
    if (!row || !item) return;
    const gap = parseFloat(getComputedStyle(row).columnGap) || 0;
    row.scrollBy({
      left: direction * (item.offsetWidth + gap),
      behavior: "instant",
    });
  };

  const onKeyDown = (event: KeyboardEvent<HTMLDivElement>) => {
    if (event.key === "ArrowRight") step(1);
    else if (event.key === "ArrowLeft") step(-1);
    else return;
    event.preventDefault();
  };

  // touch scrolls natively; a mouse drags the row
  const onPointerDown = (event: PointerEvent<HTMLDivElement>) => {
    if (event.pointerType !== "mouse" || !ref.current) return;
    drag.current = { x: event.clientX, left: ref.current.scrollLeft };
    event.currentTarget.setPointerCapture?.(event.pointerId);
  };
  const onPointerMove = (event: PointerEvent<HTMLDivElement>) => {
    if (!drag.current || !ref.current) return;
    ref.current.scrollLeft =
      drag.current.left - (event.clientX - drag.current.x);
  };
  const onPointerUp = (event: PointerEvent<HTMLDivElement>) => {
    if (!drag.current) return;
    drag.current = null;
    event.currentTarget.releasePointerCapture?.(event.pointerId);
  };

  return (
    <div
      ref={ref}
      role="region"
      aria-label={label}
      tabIndex={0}
      data-snap-row=""
      onKeyDown={onKeyDown}
      onPointerDown={onPointerDown}
      onPointerMove={onPointerMove}
      onPointerUp={onPointerUp}
      onPointerCancel={onPointerUp}
      className={clsx(
        "-mx-(--ln-margin) flex snap-x snap-mandatory gap-(--ln-device-gap) overflow-x-auto overscroll-x-contain scroll-px-(--ln-margin) px-(--ln-margin) [scrollbar-width:none] [&>*]:shrink-0 [&>*]:snap-start",
        FOCUS,
        className,
      )}
    >
      {children}
    </div>
  );
}
