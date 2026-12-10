import clsx from "clsx";
import { TILE_ASPECT } from "@/components/ui/tile-shape";
import { LandingImage } from "./LandingImage";
import { PlayMark } from "./landing-glyphs";
import { type LandingPicture } from "./landing-pictures";
import { ty } from "./landing-type";
import { Reveal } from "./motion/Reveal";

// The Reels of the feed: the app's Reel grid tile (its one 129.667 x 172
// shape at every width, 4 across, 2 px between) with the sample designers'
// pictures and a view-count chip. Display only: the Reels play in the app.
const REELS: readonly {
  picture: LandingPicture;
  alt: string;
  views: string;
}[] = [
  { picture: "look-red-carpet", alt: "A red carpet look", views: "48.2k" },
  { picture: "look-kaftan", alt: "An embroidered kaftan", views: "31.5k" },
  { picture: "market-iro-buba", alt: "An iro and buba set", views: "12.9k" },
  { picture: "market-ankara-suit", alt: "An Ankara suit", views: "9.1k" },
];

const TILE_SIZES = "(min-width: 1180px) 300px, 25vw";

export function ReelsRow({ className }: { className?: string }) {
  return (
    <div data-reels="" className={clsx("flex flex-col gap-3", className)}>
      <p className={ty("eyebrow")}>Reels</p>
      <Reveal media className="grid grid-cols-4 gap-0.5">
        {REELS.map((reel) => (
          <div
            key={reel.picture}
            data-reel-tile=""
            className={clsx("relative overflow-hidden", TILE_ASPECT)}
          >
            <LandingImage
              picture={reel.picture}
              alt={`Reel: ${reel.alt}`}
              sizes={TILE_SIZES}
              className="absolute inset-0 size-full object-cover"
            />
            <span className="absolute bottom-2 start-2 flex items-center gap-1 rounded-full bg-ln-scrim px-2 py-1 font-ln-body text-[12px] leading-4 font-semibold text-ln-on-media">
              <PlayMark />
              {reel.views}
              <span className="sr-only"> views</span>
            </span>
          </div>
        ))}
      </Reveal>
    </div>
  );
}
