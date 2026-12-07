import clsx from "clsx";
import type { CSSProperties } from "react";
import { Reveal } from "./motion/Reveal";
import { LivePhone } from "./motion/LivePhone";
import { StoreBadges } from "./StoreBadge";
import { GET_PHONES, SECTION_COPY } from "./landing-content";
import {
  PHONE_RAIL,
  PHONE_SIZES,
  PHONE_SLOT,
  Section,
  SectionHeader,
} from "./parts";

// Get the App: three phones of the app (feed, Reels, measurements), the centred header and the badges.
export function GetTheApp() {
  return (
    <Section id="get-the-app" tone="tint" labelledBy="get-heading">
      <div className="flex flex-col items-center gap-10">
        <ul
          data-grid="faces"
          className={clsx(
            PHONE_RAIL,
            "gap-[13px] self-stretch min-[744px]:gap-8",
          )}
        >
          {GET_PHONES.map((phone, index) => (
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
        <SectionHeader
          {...SECTION_COPY.getTheApp}
          titleId="get-heading"
          center
        />
        <Reveal>
          <StoreBadges className="justify-center" />
        </Reveal>
      </div>
    </Section>
  );
}
