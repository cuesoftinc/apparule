// ui-standard: px-locked (the landing frame is drawn in px, so its spacing and radii stay px)
import clsx from "clsx";
import { HOW_PHONES } from "./landing-clips";
import { SECTION_COPY, STEPS } from "./landing-content";
import type { CSSProperties } from "react";
import { Reveal } from "./motion/Reveal";
import { LivePhone } from "./motion/LivePhone";
import { FeatureCard, Section, SectionHeader } from "./parts";

// Five equal step cards on one grid: five tracks from lg; on tablets six
// tracks, three cards then two centred; one column on phones. The five
// screens of the steps, each playing its recording in a phone, sit under the
// cards in step order: five across from lg, three then two centred below.
export function HowItWorks() {
  const copy = SECTION_COPY.how;
  return (
    <Section id="how-it-works" tone="ground" screen labelledBy="how-heading">
      <div className="flex flex-col gap-10">
        <SectionHeader {...copy} titleId="how-heading" />
        <ol
          data-grid="steps"
          className="m-0 grid list-none grid-cols-1 gap-3 p-0 min-[744px]:grid-cols-6 min-[744px]:gap-4 lg:grid-cols-5"
        >
          {STEPS.map((step, index) => (
            <Reveal
              as="li"
              key={step.title}
              tilt
              radius={20}
              fill
              className={clsx(
                "min-[744px]:col-span-2 lg:col-span-1",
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
            </Reveal>
          ))}
        </ol>
        <ul
          data-grid="strip"
          className="m-0 mx-auto flex w-full max-w-[1200px] list-none flex-wrap justify-center gap-x-[13px] gap-y-6 p-0 min-[744px]:gap-x-8 lg:flex-nowrap lg:gap-x-4"
        >
          {HOW_PHONES.map((clip, index) => (
            <Reveal
              as="li"
              key={clip.alt}
              from="fan"
              plain={false}
              style={
                {
                  "--ln-fr": `${(index - (HOW_PHONES.length - 1) / 2) * 5}deg`,
                } as CSSProperties
              }
              className="w-[calc((100%-26px)/3)] min-w-0 min-[744px]:w-[calc((100%-64px)/3)] lg:w-auto lg:flex-1"
            >
              <LivePhone
                clip={clip}
                index={index}
                sizes="(min-width: 1024px) 179px, (min-width: 744px) 205px, 112px"
              />
            </Reveal>
          ))}
        </ul>
      </div>
    </Section>
  );
}
