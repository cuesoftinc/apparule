import { LandingImage } from "./LandingImage";
import { RunwayVideo } from "./RunwayVideo";
import { StoreBadges } from "./StoreBadge";
import { HERO, HERO_DESIGNER, HERO_POST } from "./landing-content";
import { ty } from "./landing-type";
import { Parallax } from "./motion/Parallax";
import { Reveal } from "./motion/Reveal";
import { DesignerCard, FeedPost, LandingButton, Section } from "./parts";

// Runway Tile: the walk picture with a real Runway Walk clip over it and its
// Motion Cue (RunwayVideo).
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
      <RunwayVideo poster="/landing/look-red-carpet.w960.webp" />
    </div>
  );
}

// The whole first screen: from y=0 under the floating nav, one screen tall,
// content centred in the room under the nav (from 744 px no gap floor, so
// content that fits never makes it taller); taller content grows it and then
// takes the section's bottom padding (useHeroFit, run by the nav).
export function Hero() {
  return (
    <Section
      id="top"
      tone="ground"
      labelledBy="hero-heading"
      className="flex min-h-screen flex-col justify-center pt-[calc(var(--landing-nav-h)+2.5rem)] supports-[height:100svh]:min-h-svh min-[744px]:pt-(--landing-nav-h) min-[744px]:pb-0 min-[744px]:data-[fit=grow]:pb-20"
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
