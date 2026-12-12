"use client";

import { useSyncExternalStore, type ReactNode } from "react";
import clsx from "clsx";
import { N_ } from "@/i18n/marker";
import { Parallax } from "./motion/Parallax";

const PHONE = "(width < 744px)";

function onPhone(notify: () => void) {
  const query = window.matchMedia(PHONE);
  query.addEventListener("change", notify);
  return () => query.removeEventListener("change", notify);
}

// The hero's art. Under 744 its three cards are one swipeable row that takes
// the height the copy leaves, a Tab stop while it scrolls; from 744 they are
// three columns standing on the hero's floor, the film in the middle and the
// tallest, and they rise past the first screen as the page scrolls.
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
      aria-label={phone ? N_("Sample runway, post and designer") : undefined}
      tabIndex={phone ? 0 : undefined}
      className={clsx(
        "flex min-h-[23rem] w-[calc(100%+2.5rem)] snap-x snap-mandatory gap-3 overflow-x-auto overscroll-x-contain scroll-px-5 [-ms-overflow-style:none] [scrollbar-width:none] [&::-webkit-scrollbar]:hidden",
        "-mx-5 px-5 pb-8 outline-offset-2",
        "min-[744px]:mx-0 min-[744px]:w-full min-[744px]:grid min-[744px]:h-auto min-[744px]:snap-none min-[744px]:grid-cols-[minmax(0,1fr)_minmax(0,1.3fr)_minmax(0,1fr)] min-[1180px]:grid-cols-[minmax(0,1fr)_minmax(0,0.85fr)_minmax(0,1fr)] min-[744px]:grid-rows-[auto] min-[744px]:items-end min-[744px]:gap-5 min-[744px]:overflow-visible min-[744px]:px-0 min-[744px]:pb-0",
      )}
    >
      {children}
    </Parallax>
  );
}
