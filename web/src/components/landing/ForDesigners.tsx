import { LookCard } from "./cards";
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

// For Designers: copy, the join button and two app screens beside a
// two-column feature grid; the promoted-posts card spans both columns and
// holds three equal cards. The two devices play left, then right.
export function ForDesigners() {
  const { cta, ...copy } = SECTION_COPY.designers;
  return (
    <Section id="designers" labelledBy="designers-heading">
      <div className="grid gap-8 min-[744px]:gap-10 lg:grid-cols-[400px_minmax(0,1fr)]">
        <div className="flex flex-col items-start gap-6 lg:self-start">
          <SectionHeader {...copy} titleId="designers-heading" />
          <LandingButton
            href="/signin"
            className="max-lg:w-full min-[744px]:max-lg:w-auto"
          >
            {cta}
          </LandingButton>
          <ul className="m-0 flex w-full list-none gap-4 p-0">
            {DESIGNER_PHONES.map((clip, index) => (
              <Reveal
                as="li"
                key={clip.alt}
                media
                step={index}
                className="w-[45%] max-w-[183px]"
              >
                <Device
                  clip={clip}
                  size="interim"
                  sizes="(min-width: 744px) 183px, 162px"
                  group="designers"
                  order={index}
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
