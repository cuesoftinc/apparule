import { LandingImage } from "./LandingImage";
import { RunwayVideo } from "./RunwayVideo";
import { StoreBadges } from "./StoreBadge";
import { DesignerCard, FeedPost } from "./cards";
import { HERO, HERO_DESIGNER, HERO_POST } from "./landing-content";
import { MEASURE, ty } from "./landing-type";
import { LandingButton, Section } from "./parts";

// Runway Tile: the walk picture with a real Runway Walk clip over it and its
// Motion Cue (RunwayVideo).
function RunwayTile() {
  return (
    <div
      data-span
      className="relative aspect-[361/418] overflow-hidden rounded-(--ln-radius-film) border border-ln-line bg-ln-surface min-[744px]:aspect-auto min-[744px]:row-span-2"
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

// The hero is on screen at load: painted in place, nothing animates.
export function Hero() {
  return (
    <Section
      id="top"
      labelledBy="hero-heading"
      padding={false}
      className="py-10 min-[744px]:py-20"
    >
      <div className="grid items-center gap-8 min-[744px]:gap-10 lg:grid-cols-[520px_minmax(0,1fr)]">
        <div className="flex flex-col items-start gap-6">
          <p className={ty("eyebrow")}>{HERO.eyebrow}</p>
          <h1 id="hero-heading" className={ty("display")}>
            {HERO.headline}
          </h1>
          <p className={`${ty("lead")} ${MEASURE.hero}`}>{HERO.lead}</p>
          <StoreBadges />
          <LandingButton
            href={HERO.secondary.href}
            variant="secondary"
            className="max-lg:w-full min-[744px]:max-lg:w-auto"
          >
            {HERO.secondary.label}
          </LandingButton>
        </div>
        <div
          data-testid="hero-art"
          data-grid="hero"
          className="grid grid-cols-1 gap-4 min-[744px]:grid-cols-2"
        >
          <div className="flex min-w-0 flex-col min-[744px]:row-span-2 [&>*]:min-w-0 [&>*]:flex-1">
            <RunwayTile />
          </div>
          <div className="flex min-w-0 flex-col [&>*]:min-w-0 [&>*]:flex-1">
            <FeedPost
              post={HERO_POST}
              peek
              eager
              sizes="(min-width: 1024px) 320px, (min-width: 744px) 332px, 361px"
            />
          </div>
          <div className="flex min-w-0 flex-col min-[744px]:col-start-2 [&>*]:min-w-0 [&>*]:flex-1">
            <DesignerCard
              designer={HERO_DESIGNER}
              imageHeight={144}
              sizes="(min-width: 744px) 332px, 361px"
            />
          </div>
        </div>
      </div>
    </Section>
  );
}
