import {
  LOOKS,
  MARKET_DESIGNER,
  MARKET_POST,
  SECTION_COPY,
} from "./landing-content";
import {
  DesignerCard,
  FeedPost,
  LookCard,
  Section,
  SectionHeader,
} from "./parts";

const LOOK_SIZES = "(min-width: 1024px) 224px, (min-width: 744px) 184px, 172px";

// Marketplace: the feed leads. One grid of three tracks (post, two look
// columns); the post spans both rows and the four cards fill two equal rows.
export function Marketplace() {
  const copy = SECTION_COPY.marketplace;
  return (
    <Section id="marketplace" tone="surface" labelledBy="marketplace-heading">
      <div className="grid gap-8 min-[744px]:gap-10 lg:grid-cols-[400px_minmax(0,1fr)]">
        <SectionHeader {...copy} titleId="marketplace-heading" />
        <div
          data-grid="market"
          className="grid grid-cols-2 gap-4 min-[744px]:auto-rows-fr min-[744px]:grid-cols-[280px_1fr_1fr]"
        >
          <FeedPost
            post={MARKET_POST}
            sizes="(min-width: 744px) 280px, 361px"
            span
            className="col-span-2 min-[744px]:col-span-1 min-[744px]:row-span-2"
          />
          <LookCard look={LOOKS.ankara} sizes={LOOK_SIZES} />
          <LookCard look={LOOKS.iro} sizes={LOOK_SIZES} />
          <LookCard look={LOOKS.kaftan} sizes={LOOK_SIZES} />
          <DesignerCard designer={MARKET_DESIGNER} sizes={LOOK_SIZES} />
        </div>
      </div>
    </Section>
  );
}
