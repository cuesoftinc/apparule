import clsx from "clsx";
import { LandingImage } from "./LandingImage";
import { RUNWAY_STRIP, SECTION_COPY, STEPS } from "./landing-content";
import { FeatureCard, Section, SectionHeader } from "./parts";

// Five equal step cards on one grid: five tracks from lg; on tablets six
// tracks, three cards then two centred; one column on phones. The runway
// strip is four equal pictures (the first two on phones).
export function HowItWorks() {
  const copy = SECTION_COPY.how;
  return (
    <Section id="how-it-works" tone="ground" labelledBy="how-heading">
      <div className="flex flex-col gap-10">
        <SectionHeader {...copy} titleId="how-heading" />
        <ol
          data-grid="steps"
          className="m-0 grid list-none grid-cols-1 gap-3 p-0 min-[744px]:grid-cols-6 min-[744px]:gap-4 lg:grid-cols-5"
        >
          {STEPS.map((step, index) => (
            <li
              key={step.title}
              className={clsx(
                "flex min-[744px]:col-span-2 lg:col-span-1",
                index === 3 && "min-[744px]:col-start-2 lg:col-start-auto",
              )}
            >
              <FeatureCard
                icon={step.icon}
                eyebrow={`Step ${index + 1}`}
                title={step.title}
                body={step.body}
                className="w-full"
              />
            </li>
          ))}
        </ol>
        <ul
          data-grid="strip"
          className="m-0 grid list-none grid-cols-2 gap-4 p-0 min-[744px]:grid-cols-4"
        >
          {RUNWAY_STRIP.map((photo, index) => (
            <li
              key={index}
              className={clsx(
                "aspect-[172/200] overflow-hidden rounded-2xl min-[744px]:aspect-[288/220]",
                index > 1 && "max-[743px]:hidden",
              )}
            >
              <LandingImage
                picture={photo.picture}
                sizes="(min-width: 1024px) 288px, (min-width: 744px) 162px, 172px"
                className="size-full object-cover"
                position={photo.position ?? "50% 20%"}
              />
            </li>
          ))}
        </ul>
      </div>
    </Section>
  );
}
