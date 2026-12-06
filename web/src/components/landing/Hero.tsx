import clsx from "clsx";
import { Play } from "lucide-react";
import { LandingImage } from "./LandingImage";
import { StoreBadges } from "./StoreBadge";
import { HERO, HERO_DESIGNER, HERO_POST } from "./landing-content";
import { TYPE } from "./landing-type";
import { Parallax } from "./motion/Parallax";
import { Reveal } from "./motion/Reveal";
import { DesignerCard, FeedPost, LandingButton, Pill, Section } from "./parts";

// Runway Tile: the walk picture with its Runway Walk badge and Motion Cue
// (a display-only progress pill, 0:12).
function RunwayTile() {
  return (
    <div
      data-span
      className="relative aspect-[361/418] overflow-hidden rounded-2xl border border-ln-line bg-ln-surface min-[744px]:aspect-auto min-[744px]:row-span-2"
    >
      <LandingImage
        picture="look-red-carpet"
        alt="A model in a long red gown walking down a red carpet"
        eager
        sizes="(min-width: 1024px) 312px, (min-width: 744px) 332px, 361px"
        className="size-full object-cover"
        position="50% 40%"
      />
      <Pill className="absolute bottom-[47px] left-[11px]">Runway Walk</Pill>
      <span
        aria-hidden="true"
        className={clsx(
          "absolute bottom-[11px] left-[11px] flex items-center gap-2 rounded-full bg-ln-ground py-1.5 pr-2.5 pl-1.5",
          TYPE.label,
        )}
      >
        <Play className="size-4 text-ln-text" strokeWidth={1.5} />
        <span className="h-1 w-14 overflow-hidden rounded-full bg-ln-line">
          <span className="ln-cue block h-1 w-[34px] origin-left bg-ln-accent" />
        </span>
        0:12
      </span>
    </div>
  );
}

export function Hero() {
  return (
    <Section id="top" tone="ground" labelledBy="hero-heading">
      <div className="grid items-center gap-8 min-[744px]:gap-10 lg:grid-cols-[520px_minmax(0,1fr)]">
        <div className="flex flex-col items-start gap-6">
          <Reveal as="p" on="load" index={0} className={TYPE.eyebrow}>
            {HERO.eyebrow}
          </Reveal>
          <Reveal
            as="h1"
            on="load"
            from="group"
            index={1}
            words
            id="hero-heading"
            className={TYPE.hero}
          >
            {HERO.headline}
          </Reveal>
          <Reveal as="p" on="load" index={3} className={TYPE.lead}>
            {HERO.lead}
          </Reveal>
          <Reveal on="load" index={4}>
            <StoreBadges />
          </Reveal>
          <Reveal
            on="load"
            index={5}
            className="max-lg:w-full min-[744px]:max-lg:w-auto"
          >
            <LandingButton
              href={HERO.secondary.href}
              variant="secondary"
              className="max-lg:w-full min-[744px]:max-lg:w-auto"
            >
              {HERO.secondary.label}
            </LandingButton>
          </Reveal>
        </div>
        <Parallax
          amplitude={44}
          origin="top"
          data-testid="hero-art"
          data-grid="hero"
          className="grid grid-cols-1 gap-4 min-[744px]:grid-cols-2"
        >
          <Reveal
            on="load"
            index={2}
            from="left"
            tilt
            fill
            className="min-[744px]:row-span-2"
          >
            <RunwayTile />
          </Reveal>
          <Reveal on="load" index={3} from="right" tilt radius={0} fill>
            <FeedPost
              post={HERO_POST}
              peek
              eager
              sizes="(min-width: 1024px) 320px, (min-width: 744px) 332px, 361px"
            />
          </Reveal>
          <Reveal
            on="load"
            index={4}
            from="right"
            tilt
            fill
            className="min-[744px]:col-start-2"
          >
            <DesignerCard
              designer={HERO_DESIGNER}
              imageHeight={144}
              sizes="(min-width: 744px) 332px, 361px"
            />
          </Reveal>
        </Parallax>
      </div>
    </Section>
  );
}
