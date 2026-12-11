// ui-standard: px-locked (the landing frame is drawn in px, so its spacing and radii stay px)
import clsx from "clsx";
import type { CSSProperties } from "react";
import { CheckMark } from "./landing-glyphs";
import { Reveal } from "./motion/Reveal";
import { LivePhone } from "./motion/LivePhone";
import { TRUST_PHONES } from "./landing-clips";
import { SECTION_COPY, TRUST_CHECKS } from "./landing-content";
import { ty } from "./landing-type";
import { Section, SectionHeader } from "./parts";
import { OBJECTS } from "./landing-objects";

// Trust: copy, two app screens (the vault and the age check) and the three
// checks on a three-track row (400, 342, the rest); stacked on phones and
// tablets.
export function Trust() {
  return (
    <Section
      id="trust"
      ground="soft"
      objects={OBJECTS.trust}
      screen
      labelledBy="trust-heading"
    >
      <div className="grid gap-8 min-[744px]:grid-cols-2 min-[744px]:gap-10 xl:grid-cols-[400px_342px_minmax(0,1fr)]">
        <div className="min-[744px]:col-span-2 xl:col-span-1">
          <SectionHeader {...SECTION_COPY.trust} titleId="trust-heading" />
        </div>
        <ul
          data-grid="trust-screens"
          className="m-0 mx-auto flex w-full max-w-[163px] list-none justify-center p-0 min-[744px]:max-w-[200px] xl:max-w-[163px]"
        >
          {TRUST_PHONES.map((clip, index) => (
            <Reveal
              as="li"
              key={clip.alt}
              from="fan"
              plain={false}
              style={
                { "--ln-fr": `${(index * 2 - 1) * 5}deg` } as CSSProperties
              }
              className="min-w-0 flex-1"
            >
              <LivePhone
                clip={clip}
                index={index}
                group="trust"
                sizes="(min-width: 1280px) 163px, (min-width: 744px) 200px, 140px"
              />
            </Reveal>
          ))}
        </ul>
        <Reveal
          as="ul"
          from="left"
          stagger
          tilt
          radius={20}
          className="m-0 flex list-none flex-col gap-2 rounded-[20px] border border-ln-line bg-ln-raised p-4"
        >
          {TRUST_CHECKS.map((check, index) => (
            <li
              key={check.title}
              className={clsx(
                "flex items-start gap-3 py-3",
                index > 0 && "border-t border-ln-line",
              )}
            >
              <span
                data-pop=""
                className="grid size-6 shrink-0 place-items-center rounded-full bg-ln-fits-tint"
              >
                <CheckMark className="text-ln-fits" />
              </span>
              <span className={clsx(ty("bodyStrong"), "min-w-0 flex-1")}>
                {check.title}
              </span>
              <span className={clsx(ty("caption"), "whitespace-nowrap")}>
                {check.trailing}
              </span>
            </li>
          ))}
        </Reveal>
      </div>
    </Section>
  );
}
