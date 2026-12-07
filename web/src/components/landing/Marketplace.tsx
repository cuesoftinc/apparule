import {
  LOOKS,
  MARKET_DESIGNER,
  MARKET_POST,
  SECTION_COPY,
} from "./landing-content";
import { Reveal } from "./motion/Reveal";
import {
  DesignerCard,
  FeedPost,
  LookCard,
  Section,
  SectionHeader,
} from "./parts";

const LOOK_SIZES = "(min-width: 1024px) 320px, (min-width: 744px) 200px, 172px";

// Marketplace: the feed leads. One grid of three tracks in the master's
// proportion (post 365, two look columns of 224); the post spans both rows and
// the four cards fill two equal rows. The header (315 wide, as the master)
// sits beside the grid from 1280 px; narrower, above it, so the look cards
// keep their width and the grid scales up to fill the row. On tablets the post
// is 292 px, the narrowest that keeps its Save hanger clear of the counts and
// leaves each card line whole.
export function Marketplace() {
  const copy = SECTION_COPY.marketplace;
  return (
    <Section id="marketplace" tone="surface" labelledBy="marketplace-heading">
      <div className="grid gap-8 min-[744px]:gap-10 xl:grid-cols-[315px_minmax(0,1fr)]">
        <SectionHeader {...copy} titleId="marketplace-heading" />
        <div
          data-grid="market"
          className="grid grid-cols-2 gap-4 min-[744px]:auto-rows-fr min-[744px]:grid-cols-[292px_minmax(0,1fr)_minmax(0,1fr)] lg:grid-cols-[minmax(0,365fr)_minmax(0,224fr)_minmax(0,224fr)]"
        >
          <Reveal
            tilt
            radius={0}
            fill
            className="col-span-2 min-[744px]:col-span-1 min-[744px]:row-span-2"
          >
            <FeedPost
              post={MARKET_POST}
              sizes="(min-width: 1024px) 530px, (min-width: 744px) 292px, 361px"
              span
            />
          </Reveal>
          <Reveal tilt fill>
            <LookCard look={LOOKS.ankara} sizes={LOOK_SIZES} />
          </Reveal>
          <Reveal tilt fill>
            <LookCard look={LOOKS.iro} sizes={LOOK_SIZES} />
          </Reveal>
          <Reveal tilt fill>
            <LookCard look={LOOKS.kaftan} sizes={LOOK_SIZES} />
          </Reveal>
          <Reveal tilt fill>
            <DesignerCard designer={MARKET_DESIGNER} sizes={LOOK_SIZES} />
          </Reveal>
        </div>
      </div>
    </Section>
  );
}
