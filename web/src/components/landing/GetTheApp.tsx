// ui-standard: px-locked (the landing frame is drawn in px, so its spacing and radii stay px)
import type { CSSProperties } from "react";
import { Reveal } from "./motion/Reveal";
import { LivePhone } from "./motion/LivePhone";
import { StoreBadges } from "./StoreBadge";
import { GET_PHONES } from "./landing-clips";
import { SECTION_COPY } from "./landing-content";
import { Section, SectionHeader } from "./parts";
import { OBJECTS } from "./landing-objects";

// Get the App: three phones of the app (feed, Reels, measurements), the centred header and the badges.
export function GetTheApp() {
  return (
    <Section
      id="get-the-app"
      ground="purple"
      objects={OBJECTS.getTheApp}
      screen
      labelledBy="get-heading"
    >
      <div className="flex flex-col items-center gap-10">
        <ul
          data-grid="faces"
          className="m-0 flex w-full max-w-[451px] list-none justify-center gap-[13px] p-0 min-[744px]:gap-8"
        >
          {GET_PHONES.map((clip, index) => (
            <Reveal
              as="li"
              key={clip.alt}
              from="fan"
              plain={false}
              style={
                {
                  "--ln-fr": `${(index - (GET_PHONES.length - 1) / 2) * 6}deg`,
                } as CSSProperties
              }
              className="min-w-0 flex-1"
            >
              <LivePhone
                clip={clip}
                index={index}
                group="get-the-app"
                sizes="(min-width: 744px) 205px, 112px"
              />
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
