import clsx from "clsx";
import { DesignerCard, FeedPost, LookCard } from "./cards";
import {
  LOOKS,
  MARKET_DESIGNER,
  MARKET_POST,
  SECTION_COPY,
} from "./landing-content";
import { Reveal } from "./motion/Reveal";
import { ReelsRow } from "./ReelsRow";
import { Section, SectionHeader } from "./parts";

const POST_SIZES =
  "(min-width: 1180px) 588px, (min-width: 744px) calc(50vw - 50px), min(480px, calc(100vw - 32px))";
const TILE_SIZES =
  "(min-width: 1180px) 282px, (min-width: 744px) calc(25vw - 35px), min(232px, calc(50vw - 24px))";
const FILL = "flex min-w-0 flex-col [&>*]:min-w-0 [&>*]:flex-1";
/** While the post and the tiles stack (phones), one centred column at most 480 wide. */
const STACK = "mx-auto w-full max-w-[480px] min-[744px]:max-w-none";

// Marketplace (spec C85 P3): the centred header, then the Feed Post in
// cols 1 to 6 (1 to 4 on tablets) beside a 2 x 2 grid of tiles in cols 7 to
// 12 (5 to 8), both starting on one top and ending on one bottom. From 834
// the post keeps its own height and the tiles stretch to it. From 744 to 833
// a tile is too narrow (151 to 173) for a stretched picture to stay portrait
// under its text, so the tiles keep 4:5 pictures and the post's picture
// takes the height instead (a 0.72 to 0.77 portrait). On phones the tiles sit
// 24 under the post with 4:5 pictures, both in one centred column at most 480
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
          className="col-span-full min-[744px]:col-[1/5] min-[744px]:max-[834px]:flex min-[1180px]:col-[1/7]"
        >
          <Reveal
            media
            className={clsx(
              STACK,
              "min-[744px]:max-[834px]:flex min-[744px]:max-[834px]:h-full",
            )}
          >
            <FeedPost
              post={MARKET_POST}
              sizes={POST_SIZES}
              stretch
              count
              className="min-[744px]:max-[834px]:w-full"
              data-end=""
              data-fit=""
            />
          </Reveal>
        </div>
        <div
          data-centred=""
          className="col-span-full flex min-[744px]:col-[5/9] min-[1180px]:col-[7/13]"
        >
          <div
            data-grid="market"
            data-row="market-tiles"
            data-end=""
            className={`${STACK} grid grid-cols-2 grid-rows-2 gap-(--ln-card-gap)`}
          >
            <Reveal media step={1} className={FILL}>
              <LookCard
                look={LOOKS.ankara}
                sizes={TILE_SIZES}
                photo="beside"
                count
              />
            </Reveal>
            <Reveal media step={2} className={FILL}>
              <LookCard
                look={LOOKS.iro}
                sizes={TILE_SIZES}
                photo="beside"
                count
              />
            </Reveal>
            <Reveal media step={3} className={FILL}>
              <LookCard
                look={LOOKS.kaftan}
                sizes={TILE_SIZES}
                photo="beside"
                count
              />
            </Reveal>
            <Reveal media step={3} className={FILL}>
              <DesignerCard
                designer={MARKET_DESIGNER}
                sizes={TILE_SIZES}
                photo="beside"
                count
              />
            </Reveal>
          </div>
        </div>
      </div>
      <ReelsRow className="mt-(--ln-block-gap)" />
    </Section>
  );
}
