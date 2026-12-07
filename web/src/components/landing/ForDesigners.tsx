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
import { Reveal } from "./motion/Reveal";
import { FeatureCard, LandingButton, Section, SectionHeader } from "./parts";

const SPONSORED_SIZES =
  "(min-width: 1024px) 226px, (min-width: 640px) 180px, 311px";
const FILL = "flex min-w-0 flex-col [&>*]:min-w-0 [&>*]:flex-1";

// For Designers (spec C85 P6). Block A on the columns: the copy and the join
// button in cols 1 to 5, vertically centred on the two devices, which sit as
// a centred pair in cols 6 to 12 and play left, then right; stacked below
// 1180, a snap row under 744. Below it, a two-column feature grid and the
// promoted-posts card with its three equal cards (P6 rebuilds these).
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
              className="mt-(--ln-lead-gap) max-[743px]:w-full"
            >
              {cta}
            </LandingButton>
          </div>
          <div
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
          </div>
        </div>
        <div className="flex flex-col gap-3 min-[744px]:gap-4">
          <ul
            data-grid="features"
            className="m-0 grid list-none grid-cols-1 gap-3 p-0 min-[744px]:auto-rows-fr min-[744px]:grid-cols-2 min-[744px]:gap-4"
          >
            {DESIGNER_FEATURES.map((feature, index) => (
              <Reveal
                as="li"
                key={feature.title}
                media
                step={index}
                className={FILL}
              >
                <FeatureCard {...feature} className="w-full" />
              </Reveal>
            ))}
          </ul>
          <Reveal media className={FILL}>
            <FeatureCard
              icon={PROMOTED.icon}
              title={PROMOTED.title}
              body={PROMOTED.body}
            >
              <ul
                data-grid="sponsored"
                className="m-0 grid w-full list-none grid-cols-2 gap-4 p-0 min-[640px]:grid-cols-3"
              >
                {PROMOTED.looks.map((key, index) => (
                  <li
                    key={key}
                    className={
                      index === 2
                        ? `${FILL} col-span-2 min-[640px]:col-span-1`
                        : FILL
                    }
                  >
                    <LookCard
                      look={SPONSORED[key]}
                      sponsored
                      sizes={SPONSORED_SIZES}
                    />
                  </li>
                ))}
              </ul>
            </FeatureCard>
          </Reveal>
        </div>
      </div>
    </Section>
  );
}
