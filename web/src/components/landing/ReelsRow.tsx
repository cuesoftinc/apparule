"use client";

import clsx from "clsx";
import { GridTile, PICTURE_GRID } from "@/components/ui/GridTile";
import { Reveal } from "./motion/Reveal";
import { ty } from "./landing-type";

// The Reels of the feed: the app's own Reel grid tile (the one 129.667 x 172
// shape at every width, 4 across), with the sample designers' pictures and view
// counts. A tile takes the visitor to Get the App, where the Reels play.
const REELS = [
  {
    src: "/landing/look-red-carpet.w480.webp",
    alt: "A red carpet look",
    views: 48200,
  },
  {
    src: "/landing/look-kaftan.w480.webp",
    alt: "An embroidered kaftan",
    views: 31500,
  },
  {
    src: "/landing/market-iro-buba.w480.webp",
    alt: "An iro and buba set",
    views: 12900,
  },
  {
    src: "/landing/market-ankara-suit.w480.webp",
    alt: "An Ankara suit",
    views: 9100,
  },
] as const;

function toApp() {
  document
    .getElementById("get-the-app")
    ?.scrollIntoView({ behavior: "smooth" });
}

export function ReelsRow({ className }: { className?: string }) {
  return (
    <div data-reels="" className={clsx("flex flex-col gap-3", className)}>
      <p className={ty("eyebrow")}>Reels</p>
      <Reveal media className={clsx(PICTURE_GRID, "grid-cols-4")}>
        {REELS.map((reel) => (
          <GridTile
            key={reel.src}
            src={reel.src}
            alt={`Reel: ${reel.alt}`}
            views={reel.views}
            onClick={toApp}
          />
        ))}
      </Reveal>
    </div>
  );
}
