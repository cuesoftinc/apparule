import { LookCard } from "./cards";
import { DeviceRow } from "./device/DeviceRow";
import { Device } from "./device/Recording";
import { DESIGNER_PHONES } from "./landing-clips";
import {
  DESIGNER_FEATURES,
  PROMOTED,
  SECTION_COPY,
  SPONSORED,
} from "./landing-content";
import { Parallax } from "./motion/Parallax";
import { Reveal } from "./motion/Reveal";
import { Feature, LandingButton, Section, SectionHeader } from "./parts";
import { SnapRow } from "./SnapRow";

/** How far the phones drift against the scroll across the section (they move together). */
const DRIFT_PX = 20;

/** A Sponsored tile: 260 in the phone snap row, a third of cols 4 to 12 (282) at desktop, a third of the content on tablets. */
const SPONSORED_SIZES =
  "(min-width: 1180px) 282px, (min-width: 744px) calc((100vw - 120px) / 3), 260px";

// For Designers (spec C85 P6), header pattern B, three blocks a block gap
// apart. A: the copy and Join as a Designer in cols 1 to 5, vertically
// centred on the two devices, a centred pair in cols 6 to 12 that plays left,
// then right; stacked below 1180, a snap row with Page Dots under 744.
// B: the four features as plain columns on the section ground (cols 1 to 3,
// 4 to 6, 7 to 9 and 10 to 12; a 2 by 2 grid on cols 1 to 4 and 5 to 8 on
// tablets; stacked 32 apart on phones). C: the Promoted Posts title block in
// cols 1 to 3 beside its three Sponsored tiles in cols 4 to 12, 282 wide
// with 4:5 pictures; on tablets the title block over three equal tiles; on
// phones a snap row of 260 tiles with Page Dots. Nothing is boxed but the
// tiles themselves.
export function ForDesigners() {
  const { cta, ...copy } = SECTION_COPY.designers;
  return (
    <Section id="designers" labelledBy="designers-heading">
      <div className="flex flex-col gap-(--ln-block-gap)">
        <div
          data-grid="designers"
          className="ln-grid items-center gap-y-(--ln-header-gap)"
        >
          <div className="col-span-full flex flex-col items-start min-[1180px]:col-[1/6]">
            <SectionHeader {...copy} titleId="designers-heading" />
            <LandingButton
              href="/signin"
              className="mt-(--ln-lead-gap) w-full min-[744px]:w-auto"
            >
              {cta}
            </LandingButton>
          </div>
          <Parallax
            amplitude={DRIFT_PX}
            data-centred=""
            className="col-span-full min-[1180px]:col-[6/13]"
          >
            <DeviceRow labelledBy="designers-heading">
              {DESIGNER_PHONES.map((clip, index) => (
                <Reveal key={clip.alt} media step={index}>
                  <Device
                    clip={clip}
                    size="pair"
                    group="designers"
                    order={index}
                  />
                </Reveal>
              ))}
            </DeviceRow>
          </Parallax>
        </div>
        <ul
          data-grid="features"
          className="ln-grid m-0 list-none gap-y-8 p-0 min-[744px]:gap-y-(--ln-header-gap)"
        >
          {DESIGNER_FEATURES.map((feature, index) => (
            <Reveal
              as="li"
              key={feature.title}
              step={index}
              className={FEATURE_SPANS[index]}
            >
              <Feature {...feature} />
            </Reveal>
          ))}
        </ul>
        <div
          data-grid="promoted"
          className="ln-grid items-start gap-y-6 min-[1180px]:gap-y-0"
        >
          <Reveal className="col-span-full min-[1180px]:col-[1/4]">
            <Feature
              icon={PROMOTED.icon}
              title={PROMOTED.title}
              body={PROMOTED.body}
            />
          </Reveal>
          <div className="col-span-full min-[1180px]:col-[4/13]">
            <SnapRow
              label={PROMOTED.title}
              row="sponsored"
              gap="card"
              dots
              className="[&>*]:w-[260px] min-[744px]:[&>*]:w-auto min-[744px]:[&>*]:flex-1 min-[744px]:[&>*]:basis-0"
            >
              {PROMOTED.looks.map((key, index) => (
                <Reveal key={key} media step={index} className="flex flex-col">
                  <LookCard
                    look={SPONSORED[key]}
                    sponsored
                    count
                    photo="portrait"
                    sizes={SPONSORED_SIZES}
                  />
                </Reveal>
              ))}
            </SnapRow>
          </div>
        </div>
      </div>
    </Section>
  );
}

/** Where each feature sits: stacked on phones, 2 by 2 on tablets, four columns of three at desktop. */
const FEATURE_SPANS = [
  "col-span-full min-[744px]:col-[1/5] min-[1180px]:col-[1/4]",
  "col-span-full min-[744px]:col-[5/9] min-[1180px]:col-[4/7]",
  "col-span-full min-[744px]:col-[1/5] min-[1180px]:col-[7/10]",
  "col-span-full min-[744px]:col-[5/9] min-[1180px]:col-[10/13]",
] as const;
