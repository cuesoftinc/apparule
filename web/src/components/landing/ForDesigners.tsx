import {
  DESIGNER_FEATURES,
  LOOKS,
  PROMOTED,
  SECTION_COPY,
} from "./landing-content";
import {
  FeatureCard,
  LandingButton,
  LookCard,
  Section,
  SectionHeader,
} from "./parts";

const SPONSORED_SIZES =
  "(min-width: 1024px) 226px, (min-width: 640px) 180px, 311px";

// For Designers: copy and the join button beside a two-column feature grid;
// the promoted-posts card spans both columns and holds three equal cards.
export function ForDesigners() {
  const { cta, ...copy } = SECTION_COPY.designers;
  return (
    <Section id="designers" tone="ground" labelledBy="designers-heading">
      <div className="grid gap-8 min-[744px]:gap-10 lg:grid-cols-[400px_minmax(0,1fr)]">
        <div className="flex flex-col items-start gap-6 lg:self-start">
          <SectionHeader {...copy} titleId="designers-heading" />
          <LandingButton
            href="/signin"
            className="max-lg:w-full min-[744px]:max-lg:w-auto"
          >
            {cta}
          </LandingButton>
        </div>
        <ul className="m-0 grid list-none grid-cols-1 gap-4 p-0 min-[744px]:grid-cols-2 min-[744px]:auto-rows-fr">
          {DESIGNER_FEATURES.map((feature) => (
            <li key={feature.title} className="flex">
              <FeatureCard {...feature} className="w-full" />
            </li>
          ))}
          <li className="flex min-[744px]:col-span-2">
            <FeatureCard
              icon={PROMOTED.icon}
              title={PROMOTED.title}
              body={PROMOTED.body}
              className="w-full"
            >
              <ul className="m-0 grid w-full list-none grid-cols-1 gap-4 p-0 min-[640px]:grid-cols-3">
                {PROMOTED.looks.map((key) => (
                  <li key={key}>
                    <LookCard
                      look={LOOKS[key]}
                      sponsored
                      sizes={SPONSORED_SIZES}
                    />
                  </li>
                ))}
              </ul>
            </FeatureCard>
          </li>
        </ul>
      </div>
    </Section>
  );
}
