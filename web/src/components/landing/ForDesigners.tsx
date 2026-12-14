import { DESIGNER_PHONES } from "./landing-clips";
import {
  DESIGNER_FEATURES,
  PROMOTED,
  SECTION_COPY,
  SPONSORED,
} from "./landing-content";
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
        <div className="flex flex-col items-start gap-6">
          <SectionHeader {...copy} titleId="designers-heading" />
          <Reveal className="max-lg:w-full min-[744px]:max-lg:w-auto">
            <LandingButton
              href="/signin"
              className="max-lg:w-full min-[744px]:max-lg:w-auto"
            >
              {cta}
            </LandingButton>
          </Reveal>
          {/* centred under the copy on phones and tablets; on desktop the pair fills the room left under the
              button, as tall as it allows (size containment: the feature column sets the row's height), so
              the phones' bottom edge meets the promoted-posts card's bottom edge (owner, 13 Dec 2026) */}
          <ul className="m-0 flex w-full list-none justify-center gap-4 p-0 lg:min-h-[280px] lg:flex-1 lg:items-end lg:justify-start lg:[container-type:size]">
            {DESIGNER_PHONES.map((clip) => (
              <Reveal
                as="li"
                key={clip.alt}
                from="fan"
                plain={false}
                className="w-[45%] max-w-[183px] lg:w-[min(45%,183px,calc(100cqh*411/869))]"
              >
                <LivePhone
                  clip={clip}
                  // one float for the pair: both phones rise and fall together, so their edges stay level
                  index={0}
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
