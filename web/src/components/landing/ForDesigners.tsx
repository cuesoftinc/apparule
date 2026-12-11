import { DESIGNER_PHONES } from "./landing-clips";
import {
  DESIGNER_FEATURES,
  PROMOTED,
  SECTION_COPY,
  SPONSORED,
} from "./landing-content";
import type { CSSProperties } from "react";
import { Reveal } from "./motion/Reveal";
import { LivePhone } from "./motion/LivePhone";
import {
  FeatureCard,
  LandingButton,
  LookCard,
  Section,
  SectionHeader,
} from "./parts";
import { OBJECTS } from "./landing-objects";

const SPONSORED_SIZES =
  "(min-width: 1024px) 226px, (min-width: 640px) 180px, 311px";

// For Designers: copy, the join button and two app screens beside a
// two-column feature grid; the promoted-posts card spans both columns and
// holds three equal cards.
export function ForDesigners() {
  const { cta, ...copy } = SECTION_COPY.designers;
  return (
    <Section
      id="designers"
      ground="ink"
      objects={OBJECTS.designers}
      screen
      labelledBy="designers-heading"
    >
      <div className="grid gap-8 min-[744px]:gap-10 lg:grid-cols-[400px_minmax(0,1fr)]">
        <div className="flex flex-col items-start gap-6 lg:self-start">
          <SectionHeader {...copy} titleId="designers-heading" />
          <Reveal className="max-lg:w-full min-[744px]:max-lg:w-auto">
            <LandingButton
              href="/signin"
              className="max-lg:w-full min-[744px]:max-lg:w-auto"
            >
              {cta}
            </LandingButton>
          </Reveal>
          <ul className="m-0 flex w-full list-none gap-4 p-0">
            {DESIGNER_PHONES.map((clip, index) => (
              <Reveal
                as="li"
                key={clip.alt}
                from="fan"
                plain={false}
                style={
                  { "--ln-fr": `${(index * 2 - 1) * 5}deg` } as CSSProperties
                }
                className="w-[45%] max-w-[183px]"
              >
                <LivePhone
                  clip={clip}
                  index={index}
                  sizes="(min-width: 744px) 183px, 162px"
                  group="designers"
                />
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
                className="m-0 grid w-full list-none grid-cols-2 gap-4 p-0 min-[640px]:grid-cols-3"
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
