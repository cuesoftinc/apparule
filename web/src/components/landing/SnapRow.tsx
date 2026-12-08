"use client";

import {
  Children,
  useEffect,
  useLayoutEffect,
  useRef,
  useState,
  type KeyboardEvent,
  type PointerEvent,
  type ReactNode,
  type RefObject,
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
  gap = "device",
  dots = false,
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
  /** The space between items: the band's device gap (16, 40, 48) or its card gap (16, 20, 24). */
  gap?: "device" | "card";
  /** Page Dots under the row while it scrolls (§1.6: every snap row has them). */
  dots?: boolean;
  children: ReactNode;
  className?: string;
}) {
  const ref = useRef<HTMLDivElement>(null);
  const wrap = useRef<HTMLDivElement>(null);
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

  const strip = (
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
        "-mx-(--ln-margin) -my-1 flex px-(--ln-margin) py-1 [&>*]:shrink-0",
        gap === "card" ? "gap-(--ln-card-gap)" : "gap-(--ln-device-gap)",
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
  if (!dots) return strip;
  return (
    <div ref={wrap}>
      {strip}
      <PageDots rowRef={wrap} count={Children.count(children)} />
    </div>
  );
}

/**
 * Page Dots (Figma Page Dots, as the app's AppPageDots draws it) under a snap
 * row: one dot per item, the item resting on the margin drawn as a 24 by 8
 * accent pill and the others as 8 px line-strong dots, 8 apart, 16 below the
 * row. Display only: never focusable, nothing moves; it shows only while the
 * row scrolls, and its box is always held under 744, so nothing shifts.
 * Every snap row that scrolls has them (the geometry guard checks it).
 */
function PageDots({
  rowRef,
  count,
}: {
  /** An element holding the snap row the dots follow. */
  rowRef: RefObject<HTMLElement | null>;
  count: number;
}) {
  const [page, setPage] = useState(0);
  const [scrolls, setScrolls] = useState(true);

  useEffect(() => {
    const row = rowRef.current?.querySelector<HTMLElement>("[data-snap-row]");
    if (!row) return;
    let frame = 0;
    const read = () => {
      frame = 0;
      const max = row.scrollWidth - row.clientWidth;
      setScrolls(max > 1);
      const item = row.firstElementChild as HTMLElement | null;
      if (!item || max <= 1) return setPage(0);
      const gap = parseFloat(getComputedStyle(row).columnGap) || 0;
      const at =
        row.scrollLeft >= max - 1
          ? count - 1
          : Math.round(row.scrollLeft / (item.offsetWidth + gap));
      setPage(Math.min(Math.max(at, 0), count - 1));
    };
    const onScroll = () => {
      if (!frame) frame = requestAnimationFrame(read);
    };
    read();
    row.addEventListener("scroll", onScroll, { passive: true });
    const watch =
      typeof ResizeObserver === "function" ? new ResizeObserver(read) : null;
    watch?.observe(row);
    return () => {
      row.removeEventListener("scroll", onScroll);
      watch?.disconnect();
      if (frame) cancelAnimationFrame(frame);
    };
  }, [rowRef, count]);

  return (
    <div
      aria-hidden="true"
      data-display=""
      data-page-dots={page + 1}
      className={clsx(
        "mt-4 flex justify-center gap-2 min-[744px]:hidden",
        !scrolls && "invisible",
      )}
    >
      {Array.from({ length: count }, (_, i) => (
        <span
          key={i}
          data-page-dot={i === page ? "on" : "off"}
          className={clsx(
            "block h-2 rounded-full",
            i === page ? "w-6 bg-ln-accent" : "w-2 bg-ln-line-strong",
          )}
        />
      ))}
    </div>
  );
}
