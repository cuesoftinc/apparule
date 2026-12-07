import clsx from "clsx";
import { HOW_PHONES, SECTION_COPY, STEPS } from "./landing-content";
import type { CSSProperties } from "react";
import { Reveal } from "./motion/Reveal";
import { LivePhone } from "./motion/LivePhone";
import {
  FeatureCard,
  PHONE_RAIL,
  PHONE_SIZES,
  PHONE_SLOT,
  Section,
  SectionHeader,
} from "./parts";

// Five step cards on one grid: five tracks from lg; on tablets two tracks,
// two rows of two and the last step across both, so every row ends on the
// grid's edges; one column on phones. Three phones of the app (capture, check, request) sit
// under the steps.
export function HowItWorks() {
  const copy = SECTION_COPY.how;
  return (
    <Section id="how-it-works" tone="ground" labelledBy="how-heading">
      <div className="flex flex-col gap-10">
        <SectionHeader {...copy} titleId="how-heading" />
        <ol
          data-grid="steps"
          className="m-0 grid list-none grid-cols-1 gap-3 p-0 min-[744px]:grid-cols-2 min-[744px]:gap-4 lg:grid-cols-5"
        >
          {STEPS.map((step, index) => (
            <Reveal
              as="li"
              key={step.title}
              tilt
              radius={20}
              fill
              className={
                index === STEPS.length - 1
                  ? "min-[744px]:col-span-2 lg:col-span-1"
                  : undefined
              }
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
          className={clsx(
            PHONE_RAIL,
            "gap-[13px] min-[744px]:gap-8 lg:gap-[49px]",
          )}
        >
          {HOW_PHONES.map((phone, index) => (
            <Reveal
              as="li"
              key={phone.screen}
              from="fan"
              style={{ "--ln-fr": `${(index - 1) * 6}deg` } as CSSProperties}
              className={clsx(PHONE_SLOT, "snap-start")}
            >
              <LivePhone {...phone} index={index} sizes={PHONE_SIZES} />
            </Reveal>
          ))}
        </ul>
      </div>
    </Section>
  );
}
