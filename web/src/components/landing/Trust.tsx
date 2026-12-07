import clsx from "clsx";
import { Device } from "./device/Recording";
import { TRUST_PHONES } from "./landing-clips";
import { CheckMark } from "./landing-glyphs";
import { SECTION_COPY, TRUST_CHECKS } from "./landing-content";
import { ty } from "./landing-type";
import { Reveal } from "./motion/Reveal";
import { Section, SectionHeader } from "./parts";

// Trust: copy, the vault at the single device size and the three checks on
// a three-track row (400, 342, the rest); copy over two columns on tablets;
// stacked on phones, the device centred.
export function Trust() {
  return (
    <Section id="trust" labelledBy="trust-heading">
      <div className="grid gap-8 min-[744px]:grid-cols-2 min-[744px]:gap-10 xl:grid-cols-[400px_342px_minmax(0,1fr)]">
        <div className="min-[744px]:col-span-2 xl:col-span-1">
          <SectionHeader {...SECTION_COPY.trust} titleId="trust-heading" />
        </div>
        <div className="flex justify-center">
          {TRUST_PHONES.map((clip) => (
            <Reveal key={clip.alt} media>
              <Device clip={clip} size="single" />
            </Reveal>
          ))}
        </div>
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
