import clsx from "clsx";
import type { CSSProperties } from "react";
import { CheckMark } from "./landing-glyphs";
import { Reveal } from "./motion/Reveal";
import { LivePhone } from "./motion/LivePhone";
import { SECTION_COPY, TRUST_CHECKS, TRUST_PHONES } from "./landing-content";
import { ty } from "./landing-type";
import {
  PHONE_GAP,
  PHONE_SIZES,
  PHONE_SLOT,
  Section,
  SectionHeader,
} from "./parts";

// Trust: copy, two app screens (the vault and the age check) and the three
// checks on a three-track row (400, the two phones' 368, the rest); stacked
// on phones; on tablets the screens' column is the pair and the checks take
// the rest. The checks card hugs its three rows, as the master draws it: top
// of the row from 1280, centred beside the phones on tablets.
export function Trust() {
  return (
    <Section id="trust" tone="ground" labelledBy="trust-heading">
      <div className="grid gap-8 min-[744px]:grid-cols-[auto_minmax(0,1fr)] min-[744px]:gap-10 xl:grid-cols-[400px_368px_minmax(0,1fr)]">
        <div className="min-[744px]:col-span-2 xl:col-span-1">
          <SectionHeader {...SECTION_COPY.trust} titleId="trust-heading" />
        </div>
        <ul
          data-grid="trust-screens"
          className={clsx("m-0 flex w-full list-none p-0", PHONE_GAP)}
        >
          {TRUST_PHONES.map((phone, index) => (
            <Reveal
              as="li"
              key={phone.screen}
              from="fan"
              style={
                { "--ln-fr": `${(index * 2 - 1) * 5}deg` } as CSSProperties
              }
              className={PHONE_SLOT}
            >
              <LivePhone {...phone} index={index} sizes={PHONE_SIZES} />
            </Reveal>
          ))}
        </ul>
        <Reveal
          as="ul"
          data-checks=""
          from="left"
          stagger
          tilt
          radius={20}
          className="m-0 flex list-none flex-col gap-2 self-center rounded-[20px] border border-ln-line bg-ln-raised p-4 xl:self-start"
        >
          {TRUST_CHECKS.map((check, index) => (
            <li
              key={check.title}
              className={clsx(
                "flex items-center gap-3 py-3",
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
