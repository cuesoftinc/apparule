import clsx from "clsx";
import { HOW_PHONES, SECTION_COPY, STEPS } from "./landing-content";
import { PhoneScreen } from "./PhoneScreen";
import { FeatureCard, Section, SectionHeader } from "./parts";

// Five equal step cards on one grid: five tracks from lg; on tablets six
// tracks, three cards then two centred; one column on phones. Three phones
// of the app (capture, check, request) sit under the steps.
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
          className="m-0 mx-auto flex w-full max-w-[830px] list-none justify-center gap-[13px] p-0 min-[744px]:gap-8 lg:gap-[49px]"
        >
          {HOW_PHONES.map((phone) => (
            <li key={phone.screen} className="min-w-0 flex-1">
              <PhoneScreen
                {...phone}
                sizes="(min-width: 1024px) 244px, (min-width: 744px) 200px, 112px"
              />
            </li>
          ))}
        </ul>
      </div>
    </Section>
  );
}
