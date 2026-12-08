import { preload } from "react-dom";
import { RunwayVideo } from "./RunwayVideo";
import { StoreBadges } from "./StoreBadge";
import { HERO } from "./landing-content";
import { MEASURE, ty } from "./landing-type";
import { LandingButton, Section } from "./parts";

/** The runway clip's own first frame (`make runway-poster`): the film's poster, fetched first. */
const RUNWAY_POSTER = "/landing/runway/runway-first.avif";
/** The film's description: its accessible name. */
const FILM_ALT = "A model in a long red gown walking down a red carpet";

// The hero (spec C85 P2, decision 1): the headline beside the runway film
// alone. It is designed per band, never stretched with the window:
// - from 1180 the section fills the first screen under the nav,
//   clamp(720, 100svh − nav, 960), and the 9:16 film stands 96 shorter than
//   it on the container's right edge (cols 8 to 12), the copy in cols 1 to 6;
// - from 744 to 1179 the copy takes cols 1 to 4 and the film cols 5 to 8 on
//   the container's right edge, at most as tall as the screen under the nav
//   less the section's 48 + 48 (never under 480), so in landscape and short
//   windows the whole hero, film and See How It Works stay on the first screen;
// - under 744 the film runs under the copy at its 393 design size, 361 wide at
//   most and never taller than the screen under the nav less 72 (never under
//   240 wide), on the copy's left edge; the actions keep their 361 column.
// It is on screen at load: painted in place, nothing animates.
export function Hero() {
  // one preload of the poster, at high priority
  preload(RUNWAY_POSTER, { as: "image", fetchPriority: "high" });
  return (
    <Section
      id="top"
      labelledBy="hero-heading"
      padding={false}
      className="pt-8 pb-10 min-[744px]:py-12 min-[1180px]:flex min-[1180px]:h-(--ln-hero-h) min-[1180px]:items-center min-[1180px]:py-0 [--ln-hero-h:clamp(720px,calc(100svh_-_var(--landing-nav-h)),960px)] [--ln-hero-phone:361px]"
    >
      <div
        data-grid="hero"
        className="ln-grid gap-y-8 min-[744px]:items-center"
      >
        <div
          data-hero-copy=""
          className="col-span-4 flex flex-col items-start min-[744px]:col-[1/5] min-[1180px]:col-[1/7]"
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
            className="mt-(--ln-lead-gap) flex w-full max-w-(--ln-hero-phone) flex-col items-start gap-3 min-[744px]:max-w-none min-[744px]:gap-4 min-[1180px]:flex-row min-[1180px]:items-center"
          >
            <StoreBadges />
            <LandingButton
              href={HERO.secondary.href}
              variant="secondary"
              className="max-[744px]:w-full"
            >
              {HERO.secondary.label}
            </LandingButton>
          </div>
        </div>
        <div
          data-testid="hero-art"
          className="col-span-4 flex justify-start min-[744px]:col-[5/9] min-[744px]:justify-end min-[1180px]:col-[8/13]"
        >
          <div
            data-hero-film=""
            className="relative aspect-[9/16] w-[min(100%,var(--ln-hero-phone),max(240px,calc((100svh_-_var(--landing-nav-h)_-_72px)*9/16)))] overflow-hidden rounded-(--ln-radius-film) bg-ln-surface min-[744px]:w-[min(100%,max(270px,calc((100svh_-_var(--landing-nav-h)_-_96px)*9/16)))] min-[1180px]:w-[min(100%,calc((var(--ln-hero-h)_-_96px)*9/16))]"
          >
            <RunwayVideo poster={RUNWAY_POSTER} alt={FILM_ALT} />
          </div>
        </div>
      </div>
    </Section>
  );
}
