import { preload } from "react-dom";
import { RunwayVideo } from "./RunwayVideo";
import { StoreBadges } from "./StoreBadge";
import { HERO, HERO_DESIGNER, HERO_POST } from "./landing-content";
import { ty } from "./landing-type";
import { Parallax } from "./motion/Parallax";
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
      className="relative aspect-[361/418] overflow-hidden rounded-2xl border border-ln-line bg-ln-surface min-[744px]:aspect-auto min-[744px]:row-span-2"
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
      labelledBy="hero-heading"
      className="pt-[calc(var(--landing-nav-h)+2.5rem)] min-[744px]:pt-[calc(var(--landing-nav-h)+var(--ap-space-24))] min-[744px]:pb-(--ap-space-24)"
    >
      <div className="grid items-center gap-8 min-[744px]:gap-10 lg:grid-cols-[520px_minmax(0,1fr)]">
        <div className="flex flex-col items-start gap-6">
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
