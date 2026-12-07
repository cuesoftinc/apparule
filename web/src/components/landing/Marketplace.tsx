import { DesignerCard, FeedPost, LookCard } from "./cards";
import {
  LOOKS,
  MARKET_DESIGNER,
  MARKET_POST,
  SECTION_COPY,
} from "./landing-content";
import { Reveal } from "./motion/Reveal";
import { Section, SectionHeader } from "./parts";

const LOOK_SIZES = "(min-width: 1024px) 224px, (min-width: 744px) 184px, 172px";
const FILL = "flex min-w-0 flex-col [&>*]:min-w-0 [&>*]:flex-1";

// Marketplace: the feed leads. One grid of three tracks (post, two look
// columns); the post spans both rows and the four cards fill two equal rows.
export function Marketplace() {
  const copy = SECTION_COPY.marketplace;
  return (
    <Section id="marketplace" labelledBy="marketplace-heading">
      <div className="grid gap-8 min-[744px]:gap-10 lg:grid-cols-[400px_minmax(0,1fr)]">
        <SectionHeader {...copy} titleId="marketplace-heading" />
        <div
          data-grid="market"
          className="grid grid-cols-2 gap-4 min-[744px]:auto-rows-fr min-[744px]:grid-cols-[280px_1fr_1fr]"
        >
          <Reveal
            media
            className={`${FILL} col-span-2 min-[744px]:col-span-1 min-[744px]:row-span-2`}
          >
            <FeedPost
              post={MARKET_POST}
              sizes="(min-width: 744px) 280px, 361px"
              span
            />
          </Reveal>
          <Reveal media step={1} className={FILL}>
            <LookCard look={LOOKS.ankara} sizes={LOOK_SIZES} />
          </Reveal>
          <Reveal media step={2} className={FILL}>
            <LookCard look={LOOKS.iro} sizes={LOOK_SIZES} />
          </Reveal>
          <Reveal media step={3} className={FILL}>
            <LookCard look={LOOKS.kaftan} sizes={LOOK_SIZES} />
          </Reveal>
          <Reveal media step={3} className={FILL}>
            <DesignerCard designer={MARKET_DESIGNER} sizes={LOOK_SIZES} />
          </Reveal>
        </div>
      </div>
    </Section>
  );
}
