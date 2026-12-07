import { Device } from "./device/Recording";
import { GET_PHONES } from "./landing-clips";
import { SECTION_COPY } from "./landing-content";
import { Reveal } from "./motion/Reveal";
import { StoreBadges } from "./StoreBadge";
import { Section, SectionHeader } from "./parts";

// Get the App: the full-bleed tint band, three phones of the app (feed,
// Reels, measurements), the centred header and the badges.
export function GetTheApp() {
  return (
    <Section id="get-the-app" tint labelledBy="get-heading">
      <div className="flex flex-col items-center gap-10">
        <ul
          data-grid="faces"
          className="m-0 flex w-full max-w-[677px] list-none justify-center gap-[13px] p-0 min-[744px]:gap-8"
        >
          {GET_PHONES.map((clip, index) => (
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
                sizes="(min-width: 744px) 205px, 112px"
                group="get-the-app"
                order={index}
              />
            </Reveal>
          ))}
        </ul>
        <SectionHeader
          {...SECTION_COPY.getTheApp}
          titleId="get-heading"
          pattern="centred"
        />
        <Reveal>
          <StoreBadges className="justify-center" />
        </Reveal>
      </div>
    </Section>
  );
}
