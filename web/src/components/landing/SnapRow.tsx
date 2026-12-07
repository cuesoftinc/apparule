"use client";

import {
  useLayoutEffect,
  useRef,
  useState,
  type KeyboardEvent,
  type PointerEvent,
  type ReactNode,
} from "react";
import clsx from "clsx";
import { FOCUS } from "./landing-type";

// A snap row (spec C85 §1.6): items side by side that scroll sideways, each
// coming to rest on the page margin. It is not a control: the cursor stays
// default and nothing changes on hover. While its items are wider than the
// row it is a region that takes the focus ring, the arrow keys move one item,
// and a mouse drag or a touch swipe scrolls it; the row runs to the window
// edges, so its first item sits on the margin and the next one peeks. While
// they fit it is a plain row: no tab stop, nothing clipped (a device's
// shadow is whole), and `centred` centres the items. The server HTML is the
// scrolling row, so a page without script never overflows sideways.
export function SnapRow({
  label,
  labelledBy,
  centred = false,
  row,
  children,
  className,
}: {
  /** The region's accessible name, or the id of the heading that names it. */
  label?: string;
  labelledBy?: string;
  /** Centre the items while they fit. */
  centred?: boolean;
  /** The row's `data-row` name: its items are like items (the geometry guard holds them to one size and top). */
  row?: string;
  children: ReactNode;
  className?: string;
}) {
  const ref = useRef<HTMLDivElement>(null);
  const drag = useRef<{ x: number; left: number } | null>(null);
  const [scrolls, setScrolls] = useState(true);

  useLayoutEffect(() => {
    const el = ref.current;
    if (!el) return;
    const measure = () => setScrolls(el.scrollWidth > el.clientWidth + 1);
    measure();
    if (typeof ResizeObserver !== "function") return;
    const watch = new ResizeObserver(measure);
    watch.observe(el);
    for (const child of el.children) watch.observe(child);
    return () => watch.disconnect();
  }, []);

  const step = (direction: 1 | -1) => {
    const el = ref.current;
    const item = el?.firstElementChild as HTMLElement | null;
    if (!el || !item) return;
    const gap = parseFloat(getComputedStyle(el).columnGap) || 0;
    el.scrollBy({
      left: direction * (item.offsetWidth + gap),
      behavior: "instant",
    });
  };

  const onKeyDown = (event: KeyboardEvent<HTMLDivElement>) => {
    if (!scrolls) return;
    if (event.key === "ArrowRight") step(1);
    else if (event.key === "ArrowLeft") step(-1);
    else return;
    event.preventDefault();
  };

  // touch scrolls natively; a mouse drags the row
  const onPointerDown = (event: PointerEvent<HTMLDivElement>) => {
    if (!scrolls || event.pointerType !== "mouse" || !ref.current) return;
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
      role={scrolls ? "region" : undefined}
      aria-label={scrolls ? label : undefined}
      aria-labelledby={scrolls ? labelledBy : undefined}
      tabIndex={scrolls ? 0 : undefined}
      data-snap-row={scrolls ? "scrolls" : "fits"}
      data-row={row}
      onKeyDown={onKeyDown}
      onPointerDown={onPointerDown}
      onPointerMove={onPointerMove}
      onPointerUp={onPointerUp}
      onPointerCancel={onPointerUp}
      className={clsx(
        "-mx-(--ln-margin) -my-1 flex gap-(--ln-device-gap) px-(--ln-margin) py-1 [&>*]:shrink-0",
        scrolls
          ? "snap-x snap-mandatory scroll-px-(--ln-margin) overflow-x-auto overscroll-x-contain [scrollbar-width:none] [&>*]:snap-start"
          : "pointer-events-none overflow-visible [&>*]:pointer-events-auto",
        centred && "[&>:first-child]:ms-auto [&>:last-child]:me-auto",
        FOCUS,
        className,
      )}
    >
      {children}
    </div>
  );
}
