import clsx from "clsx";
import { SECTION_COPY, STEPS } from "./landing-content";
import { FeatureCard, Section, SectionHeader } from "./parts";

// Five equal step cards on one grid: five tracks from lg; on tablets six
// tracks, three cards then two centred; one column on phones.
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
      </div>
    </Section>
  );
}
