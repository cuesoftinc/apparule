import clsx from "clsx";
import { DeviceRow } from "./device/DeviceRow";
import { Device } from "./device/Recording";
import { HOW_PHONES } from "./landing-clips";
import { SECTION_COPY, STEPS } from "./landing-content";
import { Reveal } from "./motion/Reveal";
import { FeatureCard, Section, SectionHeader } from "./parts";

// Five equal step cards on one grid: five tracks from lg; on tablets six
// tracks, three cards then two centred; one column on phones. Under the
// steps, one row of the app's devices at the row size (capture, measurements,
// request), a snap row where the three are wider than the content.
export function HowItWorks() {
  const copy = SECTION_COPY.how;
  return (
    <Section id="how-it-works" labelledBy="how-heading">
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
              media
              step={index}
              className={clsx(
                "flex min-w-0 flex-col min-[744px]:col-span-2 lg:col-span-1 [&>*]:min-w-0 [&>*]:flex-1",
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
        <DeviceRow labelledBy="how-heading">
          {HOW_PHONES.map((clip, index) => (
            <Reveal key={clip.alt} media step={index}>
              <Device clip={clip} size="pair" />
            </Reveal>
          ))}
        </DeviceRow>
      </div>
    </Section>
  );
}
