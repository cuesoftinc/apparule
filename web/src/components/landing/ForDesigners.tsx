import {
  DESIGNER_FEATURES,
  DESIGNER_PHONES,
  PROMOTED,
  SECTION_COPY,
  SPONSORED,
} from "./landing-content";
import clsx from "clsx";
import type { CSSProperties } from "react";
import { Reveal } from "./motion/Reveal";
import { LivePhone } from "./motion/LivePhone";
import {
  FeatureCard,
  LandingButton,
  LookCard,
  PHONE_GAP,
  PHONE_SIZES,
  PHONE_SLOT,
  Section,
  SectionHeader,
} from "./parts";

const SPONSORED_SIZES =
  "(min-width: 1280px) 226px, (min-width: 640px) 390px, 311px";

// For Designers: copy, the join button and two app screens beside a
// two-column feature grid (on tablets the screens sit beside the copy); the promoted-posts card spans both columns and
// holds three equal cards, their pictures in the master's 220:120 proportion
// at least.
export function ForDesigners() {
  const { cta, ...copy } = SECTION_COPY.designers;
  return (
    <Section id="designers" tone="ground" labelledBy="designers-heading">
      <div className="grid gap-8 min-[744px]:gap-10 xl:grid-cols-[400px_minmax(0,1fr)]">
        <div className="flex flex-col items-start gap-6 min-[744px]:max-xl:grid min-[744px]:max-xl:grid-cols-[minmax(0,1fr)_auto] min-[744px]:max-xl:items-center min-[744px]:max-xl:gap-10 xl:self-start">
          <div className="flex w-full flex-col items-start gap-6">
            <SectionHeader {...copy} titleId="designers-heading" />
            <Reveal className="max-[743px]:w-full">
              <LandingButton href="/signin" className="max-[743px]:w-full">
                {cta}
              </LandingButton>
            </Reveal>
          </div>
          <ul
            data-strip="designers"
            className={clsx("m-0 flex w-full list-none p-0", PHONE_GAP)}
          >
            {DESIGNER_PHONES.map((phone, index) => (
              <Reveal
                as="li"
                key={phone.screen}
                from="fan"
                style={
                  { "--ln-fr": `${(index * 2 - 1) * 5}deg` } as CSSProperties
                }
                className={PHONE_SLOT}
              >
                <LivePhone {...phone} index={index} sizes={PHONE_SIZES} />
              </Reveal>
            ))}
          </ul>
        </div>
        <div className="flex flex-col gap-3 min-[744px]:gap-4">
          <ul
            data-grid="features"
            className="m-0 grid list-none grid-cols-1 gap-3 p-0 min-[744px]:auto-rows-fr min-[744px]:grid-cols-2 min-[744px]:gap-4"
          >
            {DESIGNER_FEATURES.map((feature) => (
              <Reveal as="li" key={feature.title} tilt radius={20} fill>
                <FeatureCard {...feature} className="w-full" />
              </Reveal>
            ))}
          </ul>
          <Reveal fill>
            <FeatureCard
              icon={PROMOTED.icon}
              title={PROMOTED.title}
              body={PROMOTED.body}
            >
              <ul
                data-grid="sponsored"
                className="m-0 grid w-full list-none grid-cols-2 gap-4 p-0 [container-type:inline-size] [--card-photo:calc(100cqw*120/220)] min-[640px]:grid-cols-3 min-[640px]:[--card-photo:calc((100cqw_-_32px)/3*120/220)]"
              >
                {PROMOTED.looks.map((key, index) => (
                  <Reveal
                    as="li"
                    key={key}
                    tilt
                    fill
                    className={
                      index === 2
                        ? "col-span-2 min-[640px]:col-span-1"
                        : undefined
                    }
                  >
                    <LookCard
                      look={SPONSORED[key]}
                      sponsored
                      sizes={SPONSORED_SIZES}
                    />
                  </Reveal>
                ))}
              </ul>
            </FeatureCard>
          </Reveal>
        </div>
      </div>
    </Section>
  );
}
