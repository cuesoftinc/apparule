import { DeviceRow } from "./device/DeviceRow";
import { Device } from "./device/Recording";
import { GET_PHONES } from "./landing-clips";
import { SECTION_COPY } from "./landing-content";
import { Parallax } from "./motion/Parallax";
import { Reveal } from "./motion/Reveal";
import { StoreBadges } from "./StoreBadge";
import { Section, SectionHeader } from "./parts";

// Get the App (spec C85 P9): the full-bleed tint band; the centred header
// (lead at most 640, its lines balanced so none ends on an orphan), the badge row centred under it, then the iPhone
// (Reels) and the Android (feed) side by side at the pair size, centred on
// one top. Under 744 the two are a snap row, iPhone first, with Page Dots.
// The header reveals first, then the badges, then the devices 120 ms later;
// the iPhone plays first, then the Android.
export function GetTheApp() {
  return (
    <Section id="get-the-app" tint labelledBy="get-heading">
      <div data-get-the-app="" className="flex flex-col items-center">
        <SectionHeader
          {...SECTION_COPY.getTheApp}
          titleId="get-heading"
          pattern="centred"
          className="self-stretch [&>p:last-child]:max-w-[640px] [&>p:last-child]:text-balance"
        />
        <Reveal
          step={1}
          data-get-badges=""
          className="mt-(--ln-lead-gap) self-stretch"
        >
          <StoreBadges className="justify-center" />
        </Reveal>
        <Parallax amplitude={20} className="mt-(--ln-header-gap) self-stretch">
          <DeviceRow labelledBy="get-heading">
            {GET_PHONES.map((clip, index) => (
              <Reveal key={clip.alt} media step={index}>
                <Device
                  clip={clip}
                  size="pair"
                  group="get-the-app"
                  order={index}
                />
              </Reveal>
            ))}
          </DeviceRow>
        </Parallax>
      </div>
    </Section>
  );
}
