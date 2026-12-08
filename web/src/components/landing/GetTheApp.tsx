"use client";

import { useEffect, useRef, useState, type RefObject } from "react";
import clsx from "clsx";
import { DeviceRow } from "./device/DeviceRow";
import { Device } from "./device/Recording";
import { GET_PHONES } from "./landing-clips";
import { SECTION_COPY } from "./landing-content";
import { Reveal } from "./motion/Reveal";
import { StoreBadges } from "./StoreBadge";
import { Section, SectionHeader } from "./parts";

// Get the App (spec C85 P9): the full-bleed tint band; the centred header
// (lead at most 640, its lines balanced so none ends on an orphan), the badge row centred under it, then the iPhone
// (Reels) and the Android (feed) side by side at the pair size, centred on
// one top. Under 744 the two are a snap row, iPhone first, with Page Dots.
// The header reveals first, then the badges, then the devices 120 ms later;
// the iPhone plays first, then the Android.
export function GetTheApp() {
  const rowRef = useRef<HTMLDivElement>(null);
  return (
    <Section id="get-the-app" tint labelledBy="get-heading">
      <div data-get-the-app="" className="flex flex-col items-center">
        <SectionHeader
          {...SECTION_COPY.getTheApp}
          titleId="get-heading"
          pattern="centred"
          className="self-stretch [&>p:last-child]:max-w-[640px] [&>p:last-child]:text-balance"
        />
        <Reveal
          step={1}
          data-get-badges=""
          className="mt-(--ln-lead-gap) self-stretch"
        >
          <StoreBadges className="justify-center" />
        </Reveal>
        <div ref={rowRef} className="mt-(--ln-header-gap) self-stretch">
          <DeviceRow labelledBy="get-heading">
            {GET_PHONES.map((clip, index) => (
              <Reveal key={clip.alt} media step={index}>
                <Device
                  clip={clip}
                  size="pair"
                  group="get-the-app"
                  order={index}
                />
              </Reveal>
            ))}
          </DeviceRow>
          <PageDots rowRef={rowRef} count={GET_PHONES.length} />
        </div>
      </div>
    </Section>
  );
}

/**
 * Page Dots (Figma Page Dots, as the app's AppPageDots draws it): one dot per
 * item of a snap row, the item resting on the margin drawn as a 24 by 8
 * accent pill and the others as 8 px line-strong dots, 8 apart, 16 below the
 * row. Display only: never focusable, nothing moves; it shows only while the
 * row scrolls (its box is always held under 744, so nothing shifts).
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
