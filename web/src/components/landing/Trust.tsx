import clsx from "clsx";
import { Device } from "./device/Recording";
import { TRUST_PHONES } from "./landing-clips";
import { CheckMark } from "./landing-glyphs";
import { SECTION_COPY, TRUST_CHECKS } from "./landing-content";
import { ty } from "./landing-type";
import { Reveal } from "./motion/Reveal";
import { Section, SectionHeader } from "./parts";

// Trust: copy, two app screens (the vault and the age check) and the three
// checks on a three-track row (400, 342, the rest); stacked on phones and
// tablets.
export function Trust() {
  return (
    <Section id="trust" labelledBy="trust-heading">
      <div className="grid gap-8 min-[744px]:grid-cols-2 min-[744px]:gap-10 xl:grid-cols-[400px_342px_minmax(0,1fr)]">
        <div className="min-[744px]:col-span-2 xl:col-span-1">
          <SectionHeader {...SECTION_COPY.trust} titleId="trust-heading" />
        </div>
        <ul
          data-grid="trust-screens"
          className="m-0 mx-auto flex w-full max-w-[342px] list-none justify-center gap-4 p-0 max-[743px]:max-w-[287px] max-[743px]:gap-[13px]"
        >
          {TRUST_PHONES.map((clip, index) => (
            <Reveal
              as="li"
              key={clip.alt}
              media
              step={index}
              className="min-w-0 flex-1"
            >
              <Device
                clip={clip}
                size="interim"
                sizes="(min-width: 1280px) 163px, (min-width: 744px) 200px, 140px"
              />
            </Reveal>
          ))}
        </ul>
        <ul className="m-0 flex list-none flex-col gap-2 rounded-(--ln-radius-card) border border-ln-line bg-ln-raised p-4">
          {TRUST_CHECKS.map((check, index) => (
            <Reveal
              as="li"
              key={check.title}
              media
              step={index}
              data-display=""
              className={clsx(
                "flex items-start gap-3 py-3",
                index > 0 && "border-t border-ln-line",
              )}
            >
              <span className="grid size-6 shrink-0 place-items-center rounded-full bg-ln-fits-tint">
                <CheckMark className="text-ln-fits" />
              </span>
              <span className={clsx(ty("item"), "min-w-0 flex-1")}>
                {check.title}
              </span>
              <span className={clsx(ty("caption"), "whitespace-nowrap")}>
                {check.trailing}
              </span>
            </Reveal>
          ))}
        </ul>
      </div>
    </Section>
  );
}
