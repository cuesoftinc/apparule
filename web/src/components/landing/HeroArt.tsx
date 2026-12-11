"use client";

import { useSyncExternalStore, type ReactNode } from "react";
import clsx from "clsx";
import { Parallax } from "./motion/Parallax";

const PHONE = "(width < 744px)";

function onPhone(notify: () => void) {
  const query = window.matchMedia(PHONE);
  query.addEventListener("change", notify);
  return () => query.removeEventListener("change", notify);
}

// The hero's art. Under 744 its three cards are one swipeable row that takes
// the height the copy leaves (so the hero stays one screen), a Tab stop while
// it scrolls; from 744 they are a two-column grid with the film spanning both
// rows, filling the same height.
export function HeroArt({ children }: { children: ReactNode }) {
  const phone = useSyncExternalStore(
    onPhone,
    () => window.matchMedia(PHONE).matches,
    () => false,
  );
  return (
    <Parallax
      amplitude={44}
      origin="top"
      data-testid="hero-art"
      data-grid="hero"
      role={phone ? "group" : undefined}
      aria-label={phone ? "Sample runway, post and designer" : undefined}
      tabIndex={phone ? 0 : undefined}
      className={clsx(
        "flex min-h-[21rem] snap-x snap-mandatory gap-3 overflow-x-auto overscroll-x-contain scroll-px-5 [-ms-overflow-style:none] [scrollbar-width:none] [&::-webkit-scrollbar]:hidden",
        "-mx-5 px-5 outline-offset-2",
        "min-[744px]:mx-0 min-[744px]:grid min-[744px]:min-h-[26rem] min-[744px]:snap-none min-[744px]:grid-cols-2 min-[1280px]:grid-cols-[minmax(0,58fr)_minmax(0,42fr)] min-[744px]:grid-rows-[minmax(0,1fr)_auto] min-[744px]:gap-4 min-[744px]:overflow-visible min-[744px]:px-0 lg:min-h-0",
      )}
    >
      {children}
    </Parallax>
  );
}
