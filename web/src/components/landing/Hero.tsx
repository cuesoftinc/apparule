import { preload } from "react-dom";
import { RunwayVideo } from "./RunwayVideo";
import { StoreBadges } from "./StoreBadge";
import { HERO, HERO_DESIGNER, HERO_POST } from "./landing-content";
import { ty } from "./landing-type";
import { HeroArt } from "./HeroArt";
import { Reveal } from "./motion/Reveal";
import { DesignerCard, FeedPost, LandingButton, Section } from "./parts";

/** The runway clip's own first frame (`make runway-poster`): the film's poster, fetched first. */
const RUNWAY_POSTER = "/landing/runway/hero-walk-first.avif";
/** The film's description: its accessible name. */
const FILM_ALT =
  "A model in a blue wax-print mermaid gown walking down a runway";

// Runway Tile: the Runway Walk clip with its Motion Cue (RunwayVideo); its
// poster is the clip's own first frame.
function RunwayTile() {
  return (
    <div
      data-span
      className="relative h-full min-h-0 overflow-hidden rounded-(--ap-radius-xl) border border-ln-line bg-ln-surface"
    >
      <RunwayVideo poster={RUNWAY_POSTER} alt={FILM_ALT} />
    </div>
  );
}

// The whole first screen, sized by CSS alone: from y=0 under the floating nav,
// at least one screen tall (100svh, 100vh where svh is not supported), content
// centred in the room under the nav; taller content grows it, never clips.
export function Hero() {
  // one preload of the poster, at high priority
  preload(RUNWAY_POSTER, { as: "image", fetchPriority: "high" });
  return (
    <Section
      id="top"
      tone="ground"
      screen
      fill
      padding={false}
      labelledBy="hero-heading"
      className="pt-[calc(var(--landing-nav-h)+var(--ap-space-24))] pb-(--ap-space-24)"
    >
      <div className="grid flex-1 grid-rows-[auto_minmax(0,1fr)] gap-6 min-[744px]:gap-8 lg:grid-cols-[520px_minmax(0,1fr)] lg:grid-rows-1 lg:gap-10">
        <div className="flex flex-col items-start gap-5 min-[744px]:gap-6 lg:self-center">
          <Reveal as="p" on="load" index={0} className={ty("eyebrow")}>
            {HERO.eyebrow}
          </Reveal>
          <Reveal
            as="h1"
            on="load"
            from="group"
            index={1}
            words
            id="hero-heading"
            className={ty("hero")}
          >
            {HERO.headline}
          </Reveal>
          <Reveal as="p" on="load" index={3} className={ty("lead")}>
            {HERO.lead}
          </Reveal>
          <div className="flex w-full flex-col items-start gap-3 min-[744px]:flex-row min-[744px]:flex-wrap min-[744px]:items-center min-[744px]:gap-4">
            <Reveal on="load" index={4}>
              <StoreBadges />
            </Reveal>
            <Reveal on="load" index={5} className="max-md:w-full">
              <LandingButton
                href={HERO.secondary.href}
                variant="secondary"
                className="max-md:w-full"
              >
                {HERO.secondary.label}
              </LandingButton>
            </Reveal>
          </div>
        </div>
        <HeroArt>
          <Reveal
            on="load"
            index={2}
            from="left"
            tilt
            fill
            className="w-[64%] shrink-0 snap-start min-[744px]:row-span-2 min-[744px]:w-auto min-[744px]:shrink"
          >
            <RunwayTile />
          </Reveal>
          <Reveal
            on="load"
            index={3}
            from="right"
            tilt
            radius={0}
            fill
            className="w-[78%] shrink-0 snap-start min-[744px]:w-auto min-[744px]:shrink"
          >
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
            className="w-[64%] shrink-0 snap-start min-[744px]:col-start-2 min-[744px]:w-auto min-[744px]:shrink"
          >
            <DesignerCard
              designer={HERO_DESIGNER}
              imageHeight={144}
              sizes="(min-width: 744px) 332px, 361px"
            />
          </Reveal>
        </HeroArt>
      </div>
    </Section>
  );
}
