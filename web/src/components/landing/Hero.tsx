import { preload } from "react-dom";
import { N_ } from "@/i18n/marker";
import { RunwayVideo } from "./RunwayVideo";
import { StoreBadges } from "./StoreBadge";
import { HERO, HERO_DESIGNER, HERO_POST } from "./landing-content";
import { ty } from "./landing-type";
import { HeroArt } from "./HeroArt";
import { OBJECTS } from "./landing-objects";
import { Reveal } from "./motion/Reveal";
import { DesignerCard, FeedPost, LandingButton, Section } from "./parts";
import { landingAsset } from "@/lib/landing-asset";

/** The runway clip's own first frame (`make runway-poster`): the film's poster, fetched first. */
const RUNWAY_POSTER = landingAsset("/landing/runway/hero-walk-first.avif");
/** The film's description: its accessible name. */
const FILM_ALT = N_(
  "A model in a blue wax-print mermaid gown walking down a runway",
);

// Runway Tile: the Runway Walk clip with its Motion Cue (RunwayVideo); its
// poster is the clip's own first frame.
function RunwayTile() {
  return (
    <div
      data-span
      className="group/film relative aspect-[9/16] w-full overflow-hidden rounded-(--ap-radius-xl) bg-ln-surface shadow-(--ln-card-shadow)"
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
      ground="purple"
      objects={OBJECTS.hero}
      screen
      fill
      padding={false}
      labelledBy="hero-heading"
      className="pt-(--landing-nav-h) pb-12"
    >
      <div className="flex flex-1 flex-col items-center gap-10 pt-(--ap-space-24) min-[744px]:gap-14">
        <div className="flex max-w-[860px] flex-col items-center gap-6 text-center min-[744px]:gap-8">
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
          <div className="flex w-full flex-col items-center gap-4 min-[744px]:flex-row min-[744px]:flex-wrap min-[744px]:justify-center min-[744px]:gap-6">
            <Reveal on="load" index={4}>
              <StoreBadges />
            </Reveal>
            <Reveal on="load" index={5}>
              <LandingButton href={HERO.secondary.href} variant="link">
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
            className="w-[58%] shrink-0 snap-start min-[744px]:col-start-2 min-[744px]:row-start-1 min-[744px]:w-auto min-[744px]:shrink"
          >
            <RunwayTile />
          </Reveal>
          <Reveal
            on="load"
            index={3}
            from="right"
            tilt
            radius={20}
            fill
            className="w-[78%] shrink-0 snap-start min-[744px]:col-start-1 min-[744px]:row-start-1 min-[744px]:h-[76%] min-[744px]:w-auto min-[744px]:shrink"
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
            className="w-[64%] shrink-0 snap-start min-[744px]:col-start-3 min-[744px]:row-start-1 min-[744px]:h-[64%] min-[744px]:w-auto min-[744px]:shrink"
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
