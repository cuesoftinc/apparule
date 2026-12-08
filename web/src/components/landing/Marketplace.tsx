import { DesignerCard, FeedPost, LookCard } from "./cards";
import {
  LOOKS,
  MARKET_DESIGNER,
  MARKET_POST,
  SECTION_COPY,
} from "./landing-content";
import { Reveal } from "./motion/Reveal";
import { Section, SectionHeader } from "./parts";

const POST_SIZES =
  "(min-width: 1180px) 588px, (min-width: 834px) calc(50vw - 50px), min(480px, calc(100vw - 32px))";
const TILE_SIZES =
  "(min-width: 1180px) 282px, (min-width: 834px) calc(25vw - 35px), min(232px, calc(50vw - 24px))";
const FILL = "flex min-w-0 flex-col [&>*]:min-w-0 [&>*]:flex-1";
/** While the post and the tiles stack (under 834), one centred column at most 480 wide. */
const STACK = "mx-auto w-full max-w-[480px] min-[834px]:max-w-none";

// Marketplace (spec C85 P3): the centred header, then the Feed Post in
// cols 1 to 6 (1 to 4 from 834) beside a 2 x 2 grid of tiles in cols 7 to 12
// (5 to 8). The post keeps its own height and the tiles stretch to it, so
// both start on one top and end on one bottom. Under 834 the tiles sit 24
// under the post with 4:5 pictures, both in one centred column at most 480
// wide. Display only: nothing responds to hover or tap.
export function Marketplace() {
  const copy = SECTION_COPY.marketplace;
  return (
    <Section id="marketplace" labelledBy="marketplace-heading">
      <SectionHeader
        {...copy}
        pattern="centred"
        titleId="marketplace-heading"
      />
      <div
        data-grid="marketplace"
        data-ends="match"
        className="ln-grid mt-(--ln-header-gap) gap-y-6"
      >
        <div
          data-centred=""
          className="col-span-full min-[834px]:col-[1/5] min-[1180px]:col-[1/7]"
        >
          <Reveal media className={STACK}>
            <FeedPost
              post={MARKET_POST}
              sizes={POST_SIZES}
              data-end=""
              data-fit=""
            />
          </Reveal>
        </div>
        <div
          data-centred=""
          className="col-span-full flex min-[834px]:col-[5/9] min-[1180px]:col-[7/13]"
        >
          <div
            data-grid="market"
            data-row="market-tiles"
            data-end=""
            className={`${STACK} grid grid-cols-2 grid-rows-2 gap-(--ln-card-gap)`}
          >
            <Reveal media step={1} className={FILL}>
              <LookCard look={LOOKS.ankara} sizes={TILE_SIZES} photo="beside" />
            </Reveal>
            <Reveal media step={2} className={FILL}>
              <LookCard look={LOOKS.iro} sizes={TILE_SIZES} photo="beside" />
            </Reveal>
            <Reveal media step={3} className={FILL}>
              <LookCard look={LOOKS.kaftan} sizes={TILE_SIZES} photo="beside" />
            </Reveal>
            <Reveal media step={3} className={FILL}>
              <DesignerCard
                designer={MARKET_DESIGNER}
                sizes={TILE_SIZES}
                photo="beside"
              />
            </Reveal>
          </div>
        </div>
      </div>
    </Section>
  );
}
