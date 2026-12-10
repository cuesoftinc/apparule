import { preload } from "react-dom";
import { RunwayVideo } from "./RunwayVideo";
import { StoreBadges } from "./StoreBadge";
import { DesignerCard, FeedPost } from "./cards";
import { HERO, HERO_DESIGNER, HERO_POST } from "./landing-content";
import { MEASURE, ty } from "./landing-type";
import { Parallax } from "./motion/Parallax";
import { LandingButton, Section } from "./parts";

/** The runway clip's own first frame (`make runway-poster`): the film's poster, fetched first. */
const RUNWAY_POSTER = "/landing/runway/hero-walk-first.avif";
/** The film's description: its accessible name. */
const FILM_ALT =
  "A model in a blue wax-print mermaid gown walking down a runway";

// The hero (D13 restored, with C106): the headline beside the Runway Tile, the
// Feed Post and the Designer Card, and the whole first screen: it starts at
// y=0 under the floating nav, is at least one screen tall (100svh, 100vh where
// svh is not supported) and centres its content in the room under the nav;
// content taller than that grows it, never clips. It is designed per band:
// - from 1180 the copy takes cols 1 to 6 and the art cols 7 to 12: the tall
//   Runway Tile on the left, the Feed Post over the Designer Card on the right;
// - from 744 to 1179 the copy takes the full width and the art sits under it in
//   the same two columns;
// - under 744 the copy, the actions and the three cards share one centred
//   column: the content's width, at most 480 and at most as wide as a film that
//   fits the screen under the nav (never under 240).
// The cards keep the whole head in view (D16, D42). It is on screen at load:
// painted in place, nothing animates; once the page scrolls, the three cards
// drift down to 24 px behind it (a transform alone, none at the top, none
// under Reduce Motion).
export function Hero() {
  // one preload of the poster, at high priority
  preload(RUNWAY_POSTER, { as: "image", fetchPriority: "high" });
  return (
    <Section
      id="top"
      tone="ground"
      labelledBy="hero-heading"
      padding={false}
      className="flex min-h-screen flex-col justify-center pt-[calc(var(--landing-nav-h)+2rem)] pb-10 supports-[height:100svh]:min-h-svh min-[744px]:pt-[calc(var(--landing-nav-h)+3rem)] min-[744px]:pb-12 min-[1180px]:pt-(--landing-nav-h) min-[1180px]:pb-0 [--ln-hero-phone:min(480px,max(240px,calc((100svh_-_var(--landing-nav-h))*9/16)))]"
    >
      <div
        data-grid="hero"
        className="ln-grid gap-y-8 min-[744px]:items-center"
      >
        <div
          data-hero-copy=""
          className="col-span-4 mx-auto flex w-full max-w-(--ln-hero-phone) flex-col items-start min-[744px]:col-[1/9] min-[744px]:mx-0 min-[744px]:max-w-none min-[1180px]:col-[1/7]"
        >
          <p className={`${ty("eyebrow")} mb-(--ln-eyebrow-gap)`}>
            {HERO.eyebrow}
          </p>
          <h1 id="hero-heading" className={ty("display")}>
            {HERO.headline}
          </h1>
          <p className={`${ty("lead")} ${MEASURE.hero} mt-(--ln-title-gap)`}>
            {HERO.lead}
          </p>
          <div
            data-hero-actions=""
            className="mt-(--ln-lead-gap) flex w-full flex-col items-start gap-3 min-[744px]:gap-4 min-[1180px]:flex-row min-[1180px]:items-center"
          >
            <StoreBadges />
            <LandingButton
              href={HERO.secondary.href}
              variant="secondary"
              className="w-full min-[744px]:w-auto"
            >
              {HERO.secondary.label}
            </LandingButton>
          </div>
        </div>
        <Parallax
          amplitude={24}
          origin="top"
          data-testid="hero-art"
          className="col-span-4 mx-auto grid w-full max-w-(--ln-hero-phone) grid-cols-1 gap-4 min-[744px]:col-[1/9] min-[744px]:mx-0 min-[744px]:max-w-none min-[744px]:grid-cols-2 min-[1180px]:col-[7/13]"
        >
          <div
            data-hero-film=""
            className="relative aspect-[361/418] min-w-0 overflow-hidden rounded-(--ln-radius-film) border border-ln-line bg-ln-surface min-[744px]:row-span-2 min-[744px]:aspect-auto"
          >
            <RunwayVideo poster={RUNWAY_POSTER} alt={FILM_ALT} />
          </div>
          <div className="flex min-w-0 flex-col [&>*]:min-w-0 [&>*]:flex-1">
            <FeedPost
              post={HERO_POST}
              peek
              sizes="(min-width: 1180px) 288px, (min-width: 744px) 332px, 361px"
            />
          </div>
          <div className="flex min-w-0 flex-col [&>*]:min-w-0 [&>*]:flex-1">
            <DesignerCard
              designer={HERO_DESIGNER}
              imageHeight={144}
              sizes="(min-width: 1180px) 288px, (min-width: 744px) 332px, 361px"
            />
          </div>
        </Parallax>
      </div>
    </Section>
  );
}
